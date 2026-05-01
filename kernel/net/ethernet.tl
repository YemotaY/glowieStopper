// =============================================================================
// glowieStopper — Ethernet Frame Parsing / Emission
// =============================================================================
// Ethernet II framing only (DIX). We do not bother with 802.3 length
// framing — modern networks are all EtherType.
//
//   Frame layout (untagged, no VLAN):
//   ┌────────────────┬────────────────┬──────────┬───────────┐
//   │ Dest MAC (6)   │ Src MAC (6)    │ EType(2) │ Payload   │
//   └────────────────┴────────────────┴──────────┴───────────┘
//
// We never handle CRC here — the NIC does that in hardware.
// =============================================================================

module kernel.net.ethernet;

import kernel.drivers.rtl8139;
import kernel.net.arp;
import kernel.net.ipv4;

pub const ETYPE_IPV4: u16 = 0x0800;
pub const ETYPE_ARP:  u16 = 0x0806;

pub const MAC_BROADCAST: [u8; 6] = [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF];

// We treat the first 14 bytes of any frame buffer as the header. Network
// byte order is big-endian; EtherType is therefore stored high-byte-first.
pub struct EthHeader {
    dst: [u8; 6],
    src: [u8; 6],
    etype_be: u16,   // big-endian on the wire
}

pub fn etype(h: *EthHeader) -> u16 {
    return bswap16(h.*.etype_be);
}

pub fn bswap16(v: u16) -> u16 {
    return ((v & 0xFF) << 8) | ((v >> 8) & 0xFF);
}

pub fn bswap32(v: u32) -> u32 {
    return ((v & 0x000000FF) << 24)
         | ((v & 0x0000FF00) <<  8)
         | ((v & 0x00FF0000) >>  8)
         | ((v & 0xFF000000) >> 24);
}

// ─── Entry point from NIC: validate, dispatch by EtherType ─────────────────
pub fn on_frame_received(data: *u8, len: u16) -> void {
    if len < 14 { return; }          // too short to be a frame
    let h: *EthHeader = cast(*EthHeader, data);
    let payload: *u8 = data + 14;
    let plen: u16 = len - 14;

    let et: u16 = etype(h);
    if      et == ETYPE_ARP  { arp.on_packet(payload, plen, &h.*.src[0]); }
    else if et == ETYPE_IPV4 { ipv4.on_packet(payload, plen, &h.*.src[0]); }
    // Unknown EtherType: silently drop.
}

// ─── Build + send an ethernet frame ────────────────────────────────────────
// Caller provides the destination MAC, EtherType, and a payload buffer/length.
// We assemble into a scratch buffer and hand to the NIC.
const MAX_FRAME: usize = 1514;
let mut scratch: [u8; 1514];

pub fn send(dst_mac: *u8, etype_host: u16, payload: *u8, plen: usize) -> bool {
    if plen + 14 > MAX_FRAME { return false; }

    // Destination MAC.
    for i in 0..6 { scratch[i]     = dst_mac[i]; }
    // Source MAC = our card.
    let src: *u8 = rtl8139.mac_address();
    for i in 0..6 { scratch[6 + i] = src[i]; }
    // EtherType (big-endian on the wire).
    scratch[12] = cast(u8, (etype_host >> 8) & 0xFF);
    scratch[13] = cast(u8, etype_host & 0xFF);
    // Payload.
    for i in 0..plen { scratch[14 + i] = payload[i]; }

    // Pad to the 60-byte minimum (the NIC would pad for us, but being explicit
    // avoids leaking kernel memory in the frame tail).
    let mut total: usize = 14 + plen;
    while total < 60 { scratch[total] = 0; total = total + 1; }

    return rtl8139.send(&scratch[0], total);
}
