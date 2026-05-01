// kernel/net/tcp.tl
//
// Minimal TCP (RFC 793) — enough to run a tiny echo server and
// outbound HTTP GET. Purposely tiny: no timers beyond retransmit,
// no congestion control (fixed cwnd), no SACK, no window scaling,
// no timestamps, no out-of-order queue (drops and waits for retx).
//
// This is skeleton source; the state machine is wired but a few
// transitions are marked TODO and must be exercised against a real
// peer (QEMU user-mode networking is the canonical test harness).
//
// Limits:
//   - 16 simultaneous connections (MAX_CONN)
//   - 8 KiB RX + 8 KiB TX ring per connection
//   - MSS 1460 (no PMTU discovery; assumes ethernet)
//
// Depends on: kernel.net.ipv4 (send), kernel.mem.heap (alloc buffers).

import kernel.net.ipv4;
import kernel.mem.heap;
import kernel.core.print;

const MAX_CONN       : u32 = 16;
const MSS            : u32 = 1460;
const RBUF           : u32 = 8192;
const SBUF           : u32 = 8192;
const PROTO_TCP      : u8  = 6;

// TCP flags
const FIN : u8 = 0x01;
const SYN : u8 = 0x02;
const RST : u8 = 0x04;
const PSH : u8 = 0x08;
const ACK : u8 = 0x10;

// Connection states (RFC 793 figure 6)
const CLOSED       : u8 = 0;
const LISTEN       : u8 = 1;
const SYN_SENT     : u8 = 2;
const SYN_RECEIVED : u8 = 3;
const ESTABLISHED  : u8 = 4;
const FIN_WAIT_1   : u8 = 5;
const FIN_WAIT_2   : u8 = 6;
const CLOSE_WAIT   : u8 = 7;
const CLOSING      : u8 = 8;
const LAST_ACK     : u8 = 9;
const TIME_WAIT    : u8 = 10;

struct TcpHeader {
    src_port_be : u16,
    dst_port_be : u16,
    seq_be      : u32,
    ack_be      : u32,
    off_flags   : u16,   // high 4 bits = data offset (in 32-bit words)
    window_be   : u16,
    checksum_be : u16,
    urgent_be   : u16,
    // options follow, then data
}

struct TcpConn {
    state    : u8,
    local_ip : u32,
    peer_ip  : u32,
    lport    : u16,
    rport    : u16,
    snd_una  : u32,   // oldest unacknowledged
    snd_nxt  : u32,   // next to send
    rcv_nxt  : u32,   // next expected
    snd_wnd  : u16,   // peer's advertised window
    rx_buf   : *u8,
    rx_len   : u32,
    tx_buf   : *u8,
    tx_len   : u32,
    on_data  : fn(c: *TcpConn, data: *u8, len: u32) -> void,
}

static mut g_conns : [TcpConn; MAX_CONN];

fn init() -> void {
    let i : u32 = 0;
    while i < MAX_CONN {
        g_conns[i].state = CLOSED;
        i = i + 1;
    }
    // Register with IPv4 dispatcher.
    ipv4.register_proto(PROTO_TCP, on_packet);
    print.str("[tcp] initialised (");
    print.u32(MAX_CONN);
    print.str(" slots, mss=");
    print.u32(MSS);
    print.str(")\n");
}

// RFC 793 pseudo-header checksum over TCP segment.
fn tcp_checksum(src_ip: u32, dst_ip: u32, seg: *u8, seg_len: u32) -> u16 {
    let sum : u32 = 0;
    // Pseudo-header.
    sum = sum + ((src_ip >> 16) & 0xFFFF);
    sum = sum + (src_ip & 0xFFFF);
    sum = sum + ((dst_ip >> 16) & 0xFFFF);
    sum = sum + (dst_ip & 0xFFFF);
    sum = sum + PROTO_TCP as u32;
    sum = sum + seg_len;
    // Segment (same RFC-1071 sum as IP).
    let i : u32 = 0;
    while i + 1 < seg_len {
        let word : u32 = ((seg[i] as u32) << 8) | (seg[i + 1] as u32);
        sum = sum + word;
        i = i + 2;
    }
    if i < seg_len {
        sum = sum + ((seg[i] as u32) << 8);
    }
    while (sum >> 16) != 0 {
        sum = (sum & 0xFFFF) + (sum >> 16);
    }
    return (~sum) as u16;
}

fn send_segment(c: *TcpConn, flags: u8, payload: *u8, plen: u32) -> void {
    // 20-byte fixed TCP header + payload. No options.
    let total : u32 = 20 + plen;
    let seg = heap.alloc(total);
    if seg == null { return; }

    // Fill header (network byte order throughout).
    seg[0]  = (c.lport >> 8) as u8;   seg[1]  = c.lport as u8;
    seg[2]  = (c.rport >> 8) as u8;   seg[3]  = c.rport as u8;
    seg[4]  = (c.snd_nxt >> 24) as u8;
    seg[5]  = (c.snd_nxt >> 16) as u8;
    seg[6]  = (c.snd_nxt >> 8) as u8;
    seg[7]  = c.snd_nxt as u8;
    seg[8]  = (c.rcv_nxt >> 24) as u8;
    seg[9]  = (c.rcv_nxt >> 16) as u8;
    seg[10] = (c.rcv_nxt >> 8) as u8;
    seg[11] = c.rcv_nxt as u8;
    seg[12] = 0x50;                 // data offset = 5 (× 4 = 20 bytes)
    seg[13] = flags;
    seg[14] = (RBUF >> 8) as u8;    // advertise full RX buffer
    seg[15] = RBUF as u8;
    seg[16] = 0; seg[17] = 0;       // checksum placeholder
    seg[18] = 0; seg[19] = 0;       // urgent pointer

    // Copy payload.
    let i : u32 = 0;
    while i < plen {
        seg[20 + i] = payload[i];
        i = i + 1;
    }

    // Compute and patch in the checksum.
    let ck = tcp_checksum(c.local_ip, c.peer_ip, seg, total);
    seg[16] = (ck >> 8) as u8;
    seg[17] = ck as u8;

    ipv4.send(c.peer_ip, PROTO_TCP, seg, total);
    heap.free(seg);

    // Advance snd_nxt past any payload plus SYN/FIN control bytes.
    c.snd_nxt = c.snd_nxt + plen;
    if (flags & SYN) != 0 { c.snd_nxt = c.snd_nxt + 1; }
    if (flags & FIN) != 0 { c.snd_nxt = c.snd_nxt + 1; }
}

// Find the connection (or LISTEN socket) that matches a received segment.
fn match_conn(src_ip: u32, dst_ip: u32, sport: u16, dport: u16) -> *TcpConn {
    let i : u32 = 0;
    while i < MAX_CONN {
        let c = &g_conns[i];
        if c.state != CLOSED
            && c.local_ip == dst_ip
            && c.lport == dport
            && ((c.state == LISTEN) || (c.peer_ip == src_ip && c.rport == sport)) {
            return c;
        }
        i = i + 1;
    }
    return null;
}

// Entry point from IPv4.
fn on_packet(src_ip: u32, dst_ip: u32, data: *u8, len: u32) -> void {
    if len < 20 { return; }
    let sport : u16 = ((data[0] as u16) << 8) | (data[1] as u16);
    let dport : u16 = ((data[2] as u16) << 8) | (data[3] as u16);
    let seq   : u32 = ((data[4] as u32) << 24) | ((data[5] as u32) << 16)
                    | ((data[6] as u32) << 8)  | (data[7] as u32);
    let ack   : u32 = ((data[8] as u32) << 24) | ((data[9] as u32) << 16)
                    | ((data[10] as u32) << 8) | (data[11] as u32);
    let doff  : u32 = ((data[12] >> 4) as u32) * 4;
    let flags : u8  = data[13];

    if doff < 20 || doff > len { return; }

    // Validate checksum.
    if tcp_checksum(src_ip, dst_ip, data, len) != 0 { return; }

    let c = match_conn(src_ip, dst_ip, sport, dport);
    if c == null {
        // No socket: send RST (as long as the incoming segment wasn't itself a RST).
        if (flags & RST) == 0 {
            // TODO: emit a stateless RST with proper seq/ack values.
        }
        return;
    }

    let payload = &data[doff];
    let plen    = len - doff;

    // Simplified state machine — see RFC 793 section 3.9 for the full version.
    if c.state == LISTEN {
        if (flags & SYN) != 0 {
            c.peer_ip = src_ip;
            c.rport   = sport;
            c.rcv_nxt = seq + 1;
            c.snd_una = 0;
            c.snd_nxt = 0;        // TODO: pick random ISS
            send_segment(c, SYN | ACK, null, 0);
            c.state = SYN_RECEIVED;
        }
        return;
    }

    if c.state == SYN_RECEIVED {
        if (flags & ACK) != 0 && ack == c.snd_nxt {
            c.snd_una = ack;
            c.state = ESTABLISHED;
        }
        // fall through to allow data on the ACK that completed the handshake
    }

    if (flags & RST) != 0 { c.state = CLOSED; return; }

    if c.state == ESTABLISHED {
        if plen > 0 && seq == c.rcv_nxt {
            c.rcv_nxt = c.rcv_nxt + plen;
            if c.on_data != null { c.on_data(c, payload, plen); }
            send_segment(c, ACK, null, 0);
        }
        if (flags & FIN) != 0 {
            c.rcv_nxt = c.rcv_nxt + 1;
            send_segment(c, ACK, null, 0);
            c.state = CLOSE_WAIT;
        }
    }
    // TODO: FIN_WAIT_1, FIN_WAIT_2, CLOSING, LAST_ACK, TIME_WAIT.
}

// Public API --------------------------------------------------------

fn listen(local_ip: u32, port: u16, cb: fn(c: *TcpConn, data: *u8, len: u32) -> void) -> *TcpConn {
    let i : u32 = 0;
    while i < MAX_CONN {
        let c = &g_conns[i];
        if c.state == CLOSED {
            c.state    = LISTEN;
            c.local_ip = local_ip;
            c.lport    = port;
            c.on_data  = cb;
            c.rx_buf   = heap.alloc(RBUF);
            c.tx_buf   = heap.alloc(SBUF);
            return c;
        }
        i = i + 1;
    }
    return null;
}

fn send(c: *TcpConn, data: *u8, len: u32) -> i32 {
    if c.state != ESTABLISHED && c.state != CLOSE_WAIT { return -1; }
    // Send in MSS-sized segments. No retransmit queue yet — assume loss-free
    // QEMU user-mode or rely on peer's cumulative ACK to drive the caller.
    let off : u32 = 0;
    while off < len {
        let chunk = if len - off > MSS { MSS } else { len - off };
        send_segment(c, PSH | ACK, &data[off], chunk);
        off = off + chunk;
    }
    return len as i32;
}

fn close(c: *TcpConn) -> void {
    if c.state == ESTABLISHED {
        send_segment(c, FIN | ACK, null, 0);
        c.state = FIN_WAIT_1;
    } else if c.state == CLOSE_WAIT {
        send_segment(c, FIN | ACK, null, 0);
        c.state = LAST_ACK;
    } else {
        c.state = CLOSED;
    }
}
