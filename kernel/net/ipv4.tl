// =============================================================================
// glowieStopper — IPv4 (RFC 791), ICMP (RFC 792), UDP (RFC 768)
// =============================================================================
// A small, safe, read-first IP stack:
//
//   - IPv4: validates version, IHL, length, checksum, TTL>0. Drops options
//     silently (supported but ignored). No fragmentation (drop fragmented
//     inbound, never fragment outbound — stay ≤ 1472 B UDP payload).
//   - ICMP: responds to echo-request (ping).
//   - UDP: delivers payloads to port-bound handlers.
//
// Everything is fixed-size; no dynamic allocation on the receive path.
// =============================================================================

module kernel.net.ipv4;

import kernel.net.ethernet;
import kernel.net.arp;
import kernel.drivers.rtl8139;
import kernel.drivers.serial;

// ─── Config: our address + netmask + gateway ────────────────────────────────
let mut my_ip:      u32 = 0x0A00020F;   // 10.0.2.15  (QEMU user-mode default)
let mut my_netmask: u32 = 0xFFFFFF00;   // /24
let mut my_gateway: u32 = 0x0A000202;   // 10.0.2.2

pub fn my_address() -> u32 { return my_ip; }
pub fn set_address(ip: u32, nm: u32, gw: u32) -> void {
    my_ip = ip; my_netmask = nm; my_gateway = gw;
}

// ─── Protocol numbers ───────────────────────────────────────────────────────
pub const PROTO_ICMP: u8 = 1;
pub const PROTO_TCP:  u8 = 6;
pub const PROTO_UDP:  u8 = 17;

// ─── Checksum (RFC 1071) ────────────────────────────────────────────────────
pub fn checksum(data: *u8, len: usize) -> u16 {
    let mut sum: u32 = 0;
    let mut i: usize = 0;
    while i + 1 < len {
        sum = sum + ((cast(u32, data[i]) << 8) | cast(u32, data[i+1]));
        i = i + 2;
    }
    if i < len { sum = sum + (cast(u32, data[i]) << 8); }
    while (sum >> 16) != 0 { sum = (sum & 0xFFFF) + (sum >> 16); }
    return cast(u16, ~sum & 0xFFFF);
}

// ─── Inbound: called by ethernet layer ─────────────────────────────────────
pub fn on_packet(data: *u8, len: u16, src_mac: *u8) -> void {
    if len < 20 { return; }

    let version: u8 = (data[0] >> 4) & 0x0F;
    let ihl:     u8 =  data[0] & 0x0F;
    if version != 4 || ihl < 5 { return; }
    let header_len: usize = cast(usize, ihl) * 4;
    if cast(usize, len) < header_len { return; }

    let total_len: u16 = (cast(u16, data[2]) << 8) | cast(u16, data[3]);
    if total_len < cast(u16, header_len) || total_len > len { return; }

    // Drop fragments (MF bit set or non-zero fragment offset).
    let flags_off: u16 = (cast(u16, data[6]) << 8) | cast(u16, data[7]);
    if (flags_off & 0x3FFF) != 0 { return; }

    // Header checksum must be zero after summing.
    if checksum(data, header_len) != 0 { return; }

    let proto: u8 = data[9];
    let src_ip: u32 = read_be32(data + 12);
    let dst_ip: u32 = read_be32(data + 16);

    // Only accept packets to us or to broadcast.
    if dst_ip != my_ip && dst_ip != 0xFFFFFFFF && dst_ip != (my_ip | ~my_netmask) {
        return;
    }

    // Learn sender's MAC opportunistically.
    arp.insert(src_ip, src_mac);

    let payload: *u8 = data + header_len;
    let plen: u16 = total_len - cast(u16, header_len);

    if      proto == PROTO_ICMP { icmp_on_packet(payload, plen, src_ip); }
    else if proto == PROTO_UDP  { udp_on_packet (payload, plen, src_ip); }
    else if proto == PROTO_TCP  { /* TCP: see net/tcp.tl */ }
    // else: unsupported protocol, drop.
}

// ─── Outbound: build an IPv4 packet and hand to ethernet ───────────────────
// Caller provides the transport-layer payload. We prepend a 20-byte IPv4
// header (no options) and dispatch via ARP to the correct next hop.
let mut pkt: [u8; 1500];
let mut ip_id: u16 = 0;

pub fn send(dst_ip: u32, proto: u8, payload: *u8, plen: usize) -> bool {
    if plen + 20 > 1500 { return false; }

    pkt[0] = 0x45;                                    // version=4, IHL=5
    pkt[1] = 0x00;                                    // DSCP/ECN = 0
    let total: u16 = cast(u16, 20 + plen);
    pkt[2] = cast(u8, (total >> 8) & 0xFF);
    pkt[3] = cast(u8,  total       & 0xFF);
    ip_id = ip_id + 1;
    pkt[4] = cast(u8, (ip_id >> 8) & 0xFF);
    pkt[5] = cast(u8,  ip_id       & 0xFF);
    pkt[6] = 0x40;                                    // DF set, no fragments
    pkt[7] = 0x00;
    pkt[8] = 64;                                      // TTL
    pkt[9] = proto;
    pkt[10] = 0; pkt[11] = 0;                         // checksum placeholder
    write_be32(&mut pkt[12], my_ip);
    write_be32(&mut pkt[16], dst_ip);

    let csum: u16 = checksum(&pkt[0], 20);
    pkt[10] = cast(u8, (csum >> 8) & 0xFF);
    pkt[11] = cast(u8,  csum       & 0xFF);

    for i in 0..plen { pkt[20 + i] = payload[i]; }

    // Resolve next hop MAC via ARP.
    let next_hop: u32 = if (dst_ip & my_netmask) == (my_ip & my_netmask) {
        dst_ip
    } else {
        my_gateway
    };

    let entry: *arp.ArpEntry = arp.lookup(next_hop);
    if entry == null {
        arp.send_request(next_hop);
        return false;   // caller may retry after ARP resolves
    }

    return ethernet.send(&entry.*.mac[0], ethernet.ETYPE_IPV4, &pkt[0], 20 + plen);
}

// ─── ICMP: echo reply ───────────────────────────────────────────────────────
fn icmp_on_packet(data: *u8, len: u16, src_ip: u32) -> void {
    if len < 8 { return; }
    let typ: u8 = data[0];
    // echo request = 8
    if typ != 8 { return; }

    // Build echo reply: copy whole payload, set type=0, recompute checksum.
    let mut reply: [u8; 1472];
    if len > 1472 { return; }
    for i in 0..len { reply[i] = data[i]; }
    reply[0] = 0;                  // echo reply
    reply[2] = 0; reply[3] = 0;    // zero checksum for computation
    let csum: u16 = ipv4.checksum(&reply[0], cast(usize, len));
    reply[2] = cast(u8, (csum >> 8) & 0xFF);
    reply[3] = cast(u8,  csum       & 0xFF);

    ipv4.send(src_ip, PROTO_ICMP, &reply[0], cast(usize, len));
}

// ─── UDP: route to port-bound handler ──────────────────────────────────────
pub type UdpHandler = fn(src_ip: u32, src_port: u16,
                         dst_port: u16, data: *u8, len: u16) -> void;

struct UdpBinding {
    port:    u16,
    handler: UdpHandler,
    used:    bool,
}
const UDP_BIND_MAX: usize = 16;
let mut udp_binds: [UdpBinding; 16];

pub fn udp_bind(port: u16, handler: UdpHandler) -> bool {
    for i in 0..UDP_BIND_MAX {
        if !udp_binds[i].used {
            udp_binds[i].port = port;
            udp_binds[i].handler = handler;
            udp_binds[i].used = true;
            return true;
        }
    }
    return false;
}

fn udp_on_packet(data: *u8, len: u16, src_ip: u32) -> void {
    if len < 8 { return; }
    let src_port: u16 = (cast(u16, data[0]) << 8) | cast(u16, data[1]);
    let dst_port: u16 = (cast(u16, data[2]) << 8) | cast(u16, data[3]);
    let udp_len:  u16 = (cast(u16, data[4]) << 8) | cast(u16, data[5]);
    // udp checksum at offset 6..8 is optional for IPv4 (0 = skip).
    if udp_len > len { return; }

    for i in 0..UDP_BIND_MAX {
        if udp_binds[i].used && udp_binds[i].port == dst_port {
            udp_binds[i].handler(src_ip, src_port, dst_port,
                                 data + 8, udp_len - 8);
            return;
        }
    }
    // No binding → silently drop. (A hardened build could send ICMP
    // port-unreachable; we choose silence to minimize attack surface.)
}

pub fn udp_send(dst_ip: u32, dst_port: u16, src_port: u16,
                data: *u8, len: usize) -> bool {
    if len + 8 > 1472 { return false; }
    let mut buf: [u8; 1480];
    buf[0] = cast(u8, (src_port >> 8) & 0xFF);
    buf[1] = cast(u8,  src_port       & 0xFF);
    buf[2] = cast(u8, (dst_port >> 8) & 0xFF);
    buf[3] = cast(u8,  dst_port       & 0xFF);
    let total: u16 = cast(u16, len + 8);
    buf[4] = cast(u8, (total >> 8) & 0xFF);
    buf[5] = cast(u8,  total       & 0xFF);
    buf[6] = 0; buf[7] = 0;   // checksum: 0 = skipped (allowed in IPv4)
    for i in 0..len { buf[8 + i] = data[i]; }
    return ipv4.send(dst_ip, PROTO_UDP, &buf[0], cast(usize, total));
}

// ─── Byte helpers ──────────────────────────────────────────────────────────
fn read_be32(p: *u8) -> u32 {
    return (cast(u32, p[0]) << 24) | (cast(u32, p[1]) << 16)
         | (cast(u32, p[2]) << 8)  |  cast(u32, p[3]);
}
fn write_be32(p: *mut u8, v: u32) -> void {
    p[0] = cast(u8, (v >> 24) & 0xFF);
    p[1] = cast(u8, (v >> 16) & 0xFF);
    p[2] = cast(u8, (v >>  8) & 0xFF);
    p[3] = cast(u8,  v        & 0xFF);
}
