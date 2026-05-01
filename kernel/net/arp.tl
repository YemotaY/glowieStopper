// =============================================================================
// glowieStopper — ARP (Address Resolution Protocol, RFC 826)
// =============================================================================
// Resolves IPv4 → MAC for outgoing IPv4 traffic. Replies to ARP requests for
// our own address. Uses a 32-entry LRU cache.
//
// Packet format (Ethernet + IPv4):
//   u16 htype   = 1          (Ethernet)
//   u16 ptype   = 0x0800     (IPv4)
//   u8  hlen    = 6
//   u8  plen    = 4
//   u16 opcode  = 1 (request) | 2 (reply)
//   u8  sha[6]               sender MAC
//   u8  spa[4]               sender IP
//   u8  tha[6]               target MAC
//   u8  tpa[4]               target IP
//
// Total: 28 bytes. Ethernet pads to 60.
// =============================================================================

module kernel.net.arp;

import kernel.net.ethernet;
import kernel.net.ipv4;
import kernel.drivers.rtl8139;

const OP_REQUEST: u16 = 1;
const OP_REPLY:   u16 = 2;

pub struct ArpEntry {
    ip:   u32,            // IPv4 in host byte order
    mac:  [u8; 6],
    used: bool,
    age:  u32,            // for LRU eviction
}

const CACHE_SIZE: usize = 32;
let mut cache: [ArpEntry; 32];
let mut clock: u32 = 0;

// ─── Cache lookup / insert ─────────────────────────────────────────────────
pub fn lookup(ip: u32) -> *ArpEntry {
    for i in 0..CACHE_SIZE {
        if cache[i].used && cache[i].ip == ip { return &cache[i]; }
    }
    return null;
}

pub fn insert(ip: u32, mac: *u8) -> void {
    clock = clock + 1;
    // Update existing.
    for i in 0..CACHE_SIZE {
        if cache[i].used && cache[i].ip == ip {
            for k in 0..6 { cache[i].mac[k] = mac[k]; }
            cache[i].age = clock;
            return;
        }
    }
    // Find empty slot.
    for i in 0..CACHE_SIZE {
        if !cache[i].used {
            cache[i].ip = ip;
            for k in 0..6 { cache[i].mac[k] = mac[k]; }
            cache[i].used = true;
            cache[i].age = clock;
            return;
        }
    }
    // Evict LRU.
    let mut victim: usize = 0;
    let mut oldest: u32 = cache[0].age;
    for i in 1..CACHE_SIZE {
        if cache[i].age < oldest { oldest = cache[i].age; victim = i; }
    }
    cache[victim].ip = ip;
    for k in 0..6 { cache[victim].mac[k] = mac[k]; }
    cache[victim].age = clock;
}

// ─── Packet handler (called by ethernet layer) ─────────────────────────────
pub fn on_packet(data: *u8, len: u16, src_mac: *u8) -> void {
    if len < 28 { return; }

    let htype: u16 = (cast(u16, data[0]) << 8) | cast(u16, data[1]);
    let ptype: u16 = (cast(u16, data[2]) << 8) | cast(u16, data[3]);
    let hlen:  u8  = data[4];
    let plen:  u8  = data[5];
    let op:    u16 = (cast(u16, data[6]) << 8) | cast(u16, data[7]);

    if htype != 1 || ptype != ethernet.ETYPE_IPV4 || hlen != 6 || plen != 4 {
        return;
    }

    let sha: *u8 = data + 8;
    let spa_be: *u8 = data + 14;
    let tpa_be: *u8 = data + 24;

    let spa: u32 = read_be32(spa_be);
    let tpa: u32 = read_be32(tpa_be);

    // Learn sender's mapping (opportunistic cache update).
    insert(spa, sha);

    // Only respond to requests for OUR IP.
    if op == OP_REQUEST && tpa == ipv4.my_address() {
        send_reply(sha, spa);
    }
}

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

// ─── Build + send an ARP request (who-has TPA, tell ME) ────────────────────
let mut pkt: [u8; 28];

pub fn send_request(target_ip: u32) -> void {
    let my_mac: *u8 = rtl8139.mac_address();
    let my_ip:  u32 = ipv4.my_address();

    pkt[0] = 0x00; pkt[1] = 0x01;                       // htype = 1
    pkt[2] = 0x08; pkt[3] = 0x00;                       // ptype = IPv4
    pkt[4] = 6;    pkt[5] = 4;
    pkt[6] = 0x00; pkt[7] = cast(u8, OP_REQUEST);
    for i in 0..6 { pkt[8 + i]  = my_mac[i]; }
    write_be32(&mut pkt[14], my_ip);
    for i in 0..6 { pkt[18 + i] = 0x00; }               // target MAC unknown
    write_be32(&mut pkt[24], target_ip);

    ethernet.send(&ethernet.MAC_BROADCAST[0], ethernet.ETYPE_ARP, &pkt[0], 28);
}

// ─── Build + send an ARP reply ─────────────────────────────────────────────
fn send_reply(dst_mac: *u8, dst_ip: u32) -> void {
    let my_mac: *u8 = rtl8139.mac_address();
    let my_ip:  u32 = ipv4.my_address();

    pkt[0] = 0x00; pkt[1] = 0x01;
    pkt[2] = 0x08; pkt[3] = 0x00;
    pkt[4] = 6;    pkt[5] = 4;
    pkt[6] = 0x00; pkt[7] = cast(u8, OP_REPLY);
    for i in 0..6 { pkt[8 + i]  = my_mac[i]; }
    write_be32(&mut pkt[14], my_ip);
    for i in 0..6 { pkt[18 + i] = dst_mac[i]; }
    write_be32(&mut pkt[24], dst_ip);

    ethernet.send(dst_mac, ethernet.ETYPE_ARP, &pkt[0], 28);
}
