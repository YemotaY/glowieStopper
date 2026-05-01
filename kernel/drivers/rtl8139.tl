// =============================================================================
// glowieStopper — RTL8139 Ethernet Driver
// =============================================================================
// Realtek RTL8139 ("Fast Ethernet") — the simplest real NIC and the default
// card emulated by QEMU (`-netdev user -device rtl8139`). 10/100 Mbps,
// programmed via I/O ports, uses a circular receive buffer and four
// transmit buffer descriptors.
//
// Spec reference: RTL8139C(L) datasheet, chapter 6 ("Register Descriptions").
// Single-page summary: https://wiki.osdev.org/RTL8139 (description only).
//
// Safety notes:
//   - The RX ring is a single contiguous buffer owned by the NIC (DMA). We
//     never write to it from the kernel; the NIC writes packets, we read.
//   - TX buffers are validated (max 1792 bytes) before handing to the NIC.
//   - We disable promiscuous mode by default — only accept packets destined
//     to our MAC, broadcast, or multicast we're subscribed to.
//
// =============================================================================

module kernel.drivers.rtl8139;

import kernel.pci.pci;
import kernel.hal.x86_64.io;
import kernel.mem.pmm;
import kernel.mem.vmm;
import kernel.drivers.serial;
import kernel.drivers.pic;

const VENDOR_REALTEK: u16 = 0x10EC;
const DEVICE_RTL8139: u16 = 0x8139;

// ─── Register offsets (I/O port base + offset) ──────────────────────────────
const REG_MAC0:       u16 = 0x00;  // 6 bytes
const REG_MAR0:       u16 = 0x08;  // 8 bytes (multicast filter)
const REG_TSD0:       u16 = 0x10;  // TX status 0..3 (4 slots, 4 bytes each)
const REG_TSAD0:      u16 = 0x20;  // TX start addr 0..3
const REG_RBSTART:    u16 = 0x30;  // RX buffer start physical address
const REG_CMD:        u16 = 0x37;  // command register (u8)
const REG_CAPR:       u16 = 0x38;  // current address of packet read (u16)
const REG_IMR:        u16 = 0x3C;  // interrupt mask register (u16)
const REG_ISR:        u16 = 0x3E;  // interrupt status register (u16)
const REG_TCR:        u16 = 0x40;  // transmit config (u32)
const REG_RCR:        u16 = 0x44;  // receive config (u32)
const REG_CONFIG1:    u16 = 0x52;  // config register 1 (u8)

// ─── CMD bits ───────────────────────────────────────────────────────────────
const CMD_BUFE:       u8 = 0x01;   // RX buffer empty (read)
const CMD_TE:         u8 = 0x04;   // Transmitter enable
const CMD_RE:         u8 = 0x08;   // Receiver enable
const CMD_RST:        u8 = 0x10;   // Software reset

// ─── ISR bits ───────────────────────────────────────────────────────────────
const ISR_ROK:        u16 = 0x0001;  // RX OK
const ISR_RER:        u16 = 0x0002;  // RX error
const ISR_TOK:        u16 = 0x0004;  // TX OK
const ISR_TER:        u16 = 0x0008;  // TX error

// ─── Receive-config bits ────────────────────────────────────────────────────
const RCR_AAP:        u32 = 0x00000001;  // Accept all (promisc) — OFF by default
const RCR_APM:        u32 = 0x00000002;  // Accept physical match
const RCR_AM:         u32 = 0x00000004;  // Accept multicast
const RCR_AB:         u32 = 0x00000008;  // Accept broadcast
const RCR_WRAP:       u32 = 0x00000080;  // Wrap: don't require separate buffer end
const RCR_RBLEN_32K:  u32 = 0x00001800;  // RX buffer = 32K + 16 + 1500

// ─── Internal state ─────────────────────────────────────────────────────────
const RX_BUF_SIZE:    usize = 8192 + 16 + 1500;   // with WRAP set
const TX_SLOTS:       usize = 4;
const TX_BUF_SIZE:    usize = 1792;               // per slot

struct Rtl8139 {
    io_base:   u16,
    irq:       u8,
    mac:       [u8; 6],
    rx_buf:    *mut u8,
    rx_buf_pa: u64,          // physical address for DMA
    rx_offset: u16,          // current position inside rx_buf
    tx_buf:    [*mut u8; 4],
    tx_buf_pa: [u64; 4],
    tx_next:   u8,
}

let mut nic: Rtl8139;
let mut present: bool = false;

// ─── Packet-received callback (set by the network layer) ───────────────────
pub type RxCallback = fn(data: *u8, len: u16) -> void;
let mut rx_cb: RxCallback = null;

pub fn set_rx_callback(cb: RxCallback) -> void { rx_cb = cb; }

// ─── Detection & initialization ────────────────────────────────────────────
pub fn init() -> bool {
    let d: *pci.PciDevice = pci.find_by_id(VENDOR_REALTEK, DEVICE_RTL8139);
    if d == null {
        serial.println("  RTL8139: not found");
        return false;
    }

    // BAR0 is the I/O port base. Low bit = 1 means I/O space; mask it off.
    nic.io_base = cast(u16, d.*.bar[0] & 0xFFFC);
    nic.irq     = d.*.irq_line;

    pci.enable_bus_master(d);

    // Wake the card (CONFIG1 = 0x00 clears LWAKE / LWPTN).
    io.outb(nic.io_base + REG_CONFIG1, 0);

    // Software reset. Wait for RST bit to clear.
    io.outb(nic.io_base + REG_CMD, CMD_RST);
    let mut tries: u32 = 100000;
    while (io.inb(nic.io_base + REG_CMD) & CMD_RST) != 0 {
        tries = tries - 1;
        if tries == 0 {
            serial.println("  RTL8139: reset timeout");
            return false;
        }
    }

    // Allocate RX buffer (contiguous physical memory, DMA-addressable in 32-bit space).
    nic.rx_buf = pmm.alloc_dma32(RX_BUF_SIZE);
    if nic.rx_buf == null {
        serial.println("  RTL8139: RX buffer alloc failed");
        return false;
    }
    nic.rx_buf_pa = vmm.virt_to_phys(cast(u64, nic.rx_buf));
    nic.rx_offset = 0;

    // Allocate TX buffers.
    for i in 0..TX_SLOTS {
        nic.tx_buf[i] = pmm.alloc_dma32(TX_BUF_SIZE);
        if nic.tx_buf[i] == null {
            serial.println("  RTL8139: TX buffer alloc failed");
            return false;
        }
        nic.tx_buf_pa[i] = vmm.virt_to_phys(cast(u64, nic.tx_buf[i]));
    }
    nic.tx_next = 0;

    // Tell the card where the RX buffer lives.
    io.outl(nic.io_base + REG_RBSTART, cast(u32, nic.rx_buf_pa));

    // Unmask TX-OK + RX-OK + errors.
    io.outw(nic.io_base + REG_IMR, ISR_ROK | ISR_RER | ISR_TOK | ISR_TER);

    // Receive config: accept physical match + broadcast + multicast; WRAP set; 32K buffer.
    // NO promiscuous. NO runt/error packets.
    io.outl(nic.io_base + REG_RCR, RCR_APM | RCR_AB | RCR_AM | RCR_WRAP | RCR_RBLEN_32K);

    // Transmit config: default IFG, no loopback.
    io.outl(nic.io_base + REG_TCR, 0x00000700);

    // Enable RX and TX.
    io.outb(nic.io_base + REG_CMD, CMD_RE | CMD_TE);

    // Read MAC address from the card.
    for i in 0..6 {
        nic.mac[i] = io.inb(nic.io_base + REG_MAC0 + cast(u16, i));
    }

    // Unmask our IRQ on the PIC.
    pic.unmask(nic.irq);

    serial.print("  RTL8139 up: MAC=");
    for i in 0..6 {
        if i != 0 { serial.print(":"); }
        serial.print_hex8(nic.mac[i]);
    }
    serial.print(" IRQ=");
    serial.print_dec(cast(u64, nic.irq));
    serial.println("");

    present = true;
    return true;
}

pub fn mac_address() -> *u8 {
    return &nic.mac[0];
}

pub fn is_present() -> bool { return present; }

// ─── Transmit ───────────────────────────────────────────────────────────────
// Copy `len` bytes from `data` into the next free TX slot and kick the card.
// Returns false if the frame is too large or no slot is free.
pub fn send(data: *u8, len: usize) -> bool {
    if !present { return false; }
    if len == 0 || len > TX_BUF_SIZE { return false; }

    let slot: u8 = nic.tx_next;

    // Check slot is idle (OWN bit = 1 means NIC is still transmitting).
    // TSD register: bit 13 = OWN (set by CPU to 0 → NIC takes over; NIC sets to 1 when done).
    let tsd: u32 = io.inl(nic.io_base + REG_TSD0 + cast(u16, slot) * 4);
    if (tsd & 0x00002000) == 0 {
        // Still busy.
        return false;
    }

    // Copy payload (bounded by len we already validated).
    for i in 0..len {
        nic.tx_buf[cast(usize, slot)][i] = data[i];
    }

    // Program TX start address for this slot (physical address).
    io.outl(nic.io_base + REG_TSAD0 + cast(u16, slot) * 4,
            cast(u32, nic.tx_buf_pa[cast(usize, slot)]));

    // Write length (bits 12:0) and clear OWN bit to hand to NIC.
    io.outl(nic.io_base + REG_TSD0 + cast(u16, slot) * 4, cast(u32, len) & 0x1FFF);

    nic.tx_next = (slot + 1) % cast(u8, TX_SLOTS);
    return true;
}

// ─── Interrupt service routine ──────────────────────────────────────────────
pub fn irq_handler() -> void {
    let status: u16 = io.inw(nic.io_base + REG_ISR);
    // Ack by writing back (RTL8139 quirk: write-1-to-clear).
    io.outw(nic.io_base + REG_ISR, status);

    if (status & ISR_ROK) != 0 { drain_rx(); }
    // TX completion / errors: no userspace-visible action needed beyond ack.
}

// ─── Drain the receive ring ─────────────────────────────────────────────────
// RTL8139 RX packet format:
//   [0..1]  header (status, with bit 0 = ROK)
//   [2..3]  length (including 4-byte Ethernet CRC)
//   [4..N]  frame bytes
// Packets are dword-aligned.
fn drain_rx() -> void {
    while (io.inb(nic.io_base + REG_CMD) & CMD_BUFE) == 0 {
        let p: *u8 = nic.rx_buf + cast(usize, nic.rx_offset);
        let header: u16 = cast(u16, p[0]) | (cast(u16, p[1]) << 8);
        let length: u16 = cast(u16, p[2]) | (cast(u16, p[3]) << 8);

        // ROK?
        if (header & 0x0001) != 0 && length >= 14 && length <= 1518 {
            if rx_cb != null {
                rx_cb(p + 4, length - 4);   // strip the 4-byte CRC
            }
        }
        // Else: packet is corrupted; drop.

        // Advance: 4-byte header + payload, dword aligned.
        let adv: u32 = (cast(u32, length) + 4 + 3) & ~cast(u32, 3);
        nic.rx_offset = cast(u16, (cast(u32, nic.rx_offset) + adv) % cast(u32, RX_BUF_SIZE));
        io.outw(nic.io_base + REG_CAPR, cast(u16, cast(u32, nic.rx_offset) - 0x10));
    }
}
