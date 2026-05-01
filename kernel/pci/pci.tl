// =============================================================================
// glowieStopper — PCI Configuration Space Enumerator
// =============================================================================
// Scans the PCI bus using the legacy I/O-port mechanism (CF8/CFC) so the
// kernel can discover devices (NIC, disk controllers, etc.) without requiring
// ACPI. Works on every x86 machine from the last 25+ years.
//
// References:
//   - PCI Local Bus Specification Rev 3.0, Section 6
//   - OSDev wiki: https://wiki.osdev.org/PCI  (description only, not code)
//
// This scans buses 0..255, devices 0..31, functions 0..7 and records every
// non-empty device in a static table. Callers (NIC driver, etc.) walk that
// table to find devices by vendor/device ID or by class code.
// =============================================================================

module kernel.pci.pci;

import kernel.hal.x86_64.io;
import kernel.drivers.serial;

// ─── PCI Configuration Address / Data Ports ─────────────────────────────────
const PCI_CONFIG_ADDRESS: u16 = 0xCF8;
const PCI_CONFIG_DATA:    u16 = 0xCFC;

// ─── Configuration Space Offsets (header type 0) ────────────────────────────
pub const PCI_OFF_VENDOR_ID:    u8 = 0x00;  // u16
pub const PCI_OFF_DEVICE_ID:    u8 = 0x02;  // u16
pub const PCI_OFF_COMMAND:      u8 = 0x04;  // u16
pub const PCI_OFF_STATUS:       u8 = 0x06;  // u16
pub const PCI_OFF_REVISION:     u8 = 0x08;  // u8
pub const PCI_OFF_PROG_IF:      u8 = 0x09;  // u8
pub const PCI_OFF_SUBCLASS:     u8 = 0x0A;  // u8
pub const PCI_OFF_CLASS:        u8 = 0x0B;  // u8
pub const PCI_OFF_HEADER_TYPE:  u8 = 0x0E;  // u8
pub const PCI_OFF_BAR0:         u8 = 0x10;  // u32
pub const PCI_OFF_BAR1:         u8 = 0x14;
pub const PCI_OFF_BAR2:         u8 = 0x18;
pub const PCI_OFF_BAR3:         u8 = 0x1C;
pub const PCI_OFF_BAR4:         u8 = 0x20;
pub const PCI_OFF_BAR5:         u8 = 0x24;
pub const PCI_OFF_INTERRUPT:    u8 = 0x3C;  // u8 (IRQ line)

// ─── Command register bits ──────────────────────────────────────────────────
pub const PCI_CMD_IO_SPACE:     u16 = 0x0001;
pub const PCI_CMD_MEMORY_SPACE: u16 = 0x0002;
pub const PCI_CMD_BUS_MASTER:   u16 = 0x0004;

// ─── Device record ──────────────────────────────────────────────────────────
pub struct PciDevice {
    bus:       u8,
    device:    u8,
    function:  u8,
    vendor_id: u16,
    device_id: u16,
    class:     u8,
    subclass:  u8,
    prog_if:   u8,
    irq_line:  u8,
    bar: [u32; 6],
}

const MAX_DEVICES: usize = 64;
let mut devices: [PciDevice; 64];
let mut device_count: usize = 0;

// ─── Low-level config access ────────────────────────────────────────────────
fn make_address(bus: u8, dev: u8, func: u8, off: u8) -> u32 {
    // bit 31    = enable
    // bits 23:16 = bus
    // bits 15:11 = device
    // bits 10:8  = function
    // bits 7:2   = register (dword-aligned)
    return 0x80000000
         | (cast(u32, bus)  << 16)
         | (cast(u32, dev)  << 11)
         | (cast(u32, func) <<  8)
         | (cast(u32, off)  & 0xFC);
}

pub fn read32(bus: u8, dev: u8, func: u8, off: u8) -> u32 {
    io.outl(PCI_CONFIG_ADDRESS, make_address(bus, dev, func, off));
    return io.inl(PCI_CONFIG_DATA);
}

pub fn read16(bus: u8, dev: u8, func: u8, off: u8) -> u16 {
    let v: u32 = read32(bus, dev, func, off);
    return cast(u16, (v >> ((cast(u32, off) & 2) * 8)) & 0xFFFF);
}

pub fn read8(bus: u8, dev: u8, func: u8, off: u8) -> u8 {
    let v: u32 = read32(bus, dev, func, off);
    return cast(u8, (v >> ((cast(u32, off) & 3) * 8)) & 0xFF);
}

pub fn write32(bus: u8, dev: u8, func: u8, off: u8, val: u32) -> void {
    io.outl(PCI_CONFIG_ADDRESS, make_address(bus, dev, func, off));
    io.outl(PCI_CONFIG_DATA, val);
}

pub fn write16(bus: u8, dev: u8, func: u8, off: u8, val: u16) -> void {
    // Read-modify-write for sub-dword writes.
    let shift: u32 = (cast(u32, off) & 2) * 8;
    let v: u32 = read32(bus, dev, func, off);
    let mask: u32 = ~(cast(u32, 0xFFFF) << shift);
    let nv: u32 = (v & mask) | (cast(u32, val) << shift);
    write32(bus, dev, func, off, nv);
}

// ─── Enumeration ────────────────────────────────────────────────────────────
fn probe(bus: u8, dev: u8, func: u8) -> bool {
    let vid: u16 = read16(bus, dev, func, PCI_OFF_VENDOR_ID);
    if vid == 0xFFFF { return false; }   // no device

    if device_count >= MAX_DEVICES { return true; }  // table full; stop adding

    let d: *mut PciDevice = &mut devices[device_count];
    d.*.bus       = bus;
    d.*.device    = dev;
    d.*.function  = func;
    d.*.vendor_id = vid;
    d.*.device_id = read16(bus, dev, func, PCI_OFF_DEVICE_ID);
    d.*.class     = read8 (bus, dev, func, PCI_OFF_CLASS);
    d.*.subclass  = read8 (bus, dev, func, PCI_OFF_SUBCLASS);
    d.*.prog_if   = read8 (bus, dev, func, PCI_OFF_PROG_IF);
    d.*.irq_line  = read8 (bus, dev, func, PCI_OFF_INTERRUPT);
    for i in 0..6u32 {
        d.*.bar[cast(usize, i)] = read32(bus, dev, func, cast(u8, PCI_OFF_BAR0 + i * 4));
    }
    device_count = device_count + 1;
    return true;
}

pub fn init() -> void {
    device_count = 0;
    for bus in 0..256u32 {
        for dev in 0..32u32 {
            // Probe function 0 first; if it's a multifunction device, probe all.
            if !probe(cast(u8, bus), cast(u8, dev), 0) { continue; }
            let ht: u8 = read8(cast(u8, bus), cast(u8, dev), 0, PCI_OFF_HEADER_TYPE);
            if (ht & 0x80) != 0 {
                for func in 1..8u32 {
                    probe(cast(u8, bus), cast(u8, dev), cast(u8, func));
                }
            }
        }
    }
    serial.print("  PCI: ");
    serial.print_dec(cast(u64, device_count));
    serial.println(" devices found");
}

// ─── Lookup helpers ─────────────────────────────────────────────────────────
pub fn find_by_id(vid: u16, did: u16) -> *PciDevice {
    for i in 0..device_count {
        if devices[i].vendor_id == vid && devices[i].device_id == did {
            return &devices[i];
        }
    }
    return null;
}

pub fn find_by_class(class: u8, subclass: u8) -> *PciDevice {
    for i in 0..device_count {
        if devices[i].class == class && devices[i].subclass == subclass {
            return &devices[i];
        }
    }
    return null;
}

pub fn enable_bus_master(d: *PciDevice) -> void {
    let cmd: u16 = read16(d.*.bus, d.*.device, d.*.function, PCI_OFF_COMMAND);
    write16(d.*.bus, d.*.device, d.*.function, PCI_OFF_COMMAND,
            cmd | PCI_CMD_BUS_MASTER | PCI_CMD_IO_SPACE | PCI_CMD_MEMORY_SPACE);
}
