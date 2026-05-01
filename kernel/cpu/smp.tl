// =============================================================================
// glowieStopper Kernel — Symmetric Multi-Processing (SMP)
// =============================================================================
// Detects and initializes additional CPU cores via the Local APIC and
// ACPI MADT. APs (Application Processors) are booted using SIPI.
// =============================================================================

module kernel.cpu.smp;

import kernel.hal;
import kernel.drivers.serial;
import kernel.mem.pmm;
import lib.core.mem;

// =============================================================================
// Constants
// =============================================================================
const LAPIC_BASE_MSR:    u32 = 0x1B;
const LAPIC_ID:          u32 = 0x020;
const LAPIC_VERSION:     u32 = 0x030;
const LAPIC_EOI:         u32 = 0x0B0;
const LAPIC_SPURIOUS:    u32 = 0x0F0;
const LAPIC_ICR_LOW:     u32 = 0x300;
const LAPIC_ICR_HIGH:    u32 = 0x310;

const ICR_INIT:          u32 = 0x00000500;
const ICR_STARTUP:       u32 = 0x00000600;
const ICR_LEVEL_ASSERT:  u32 = 0x00004000;
const ICR_DELIVERY_STATUS: u32 = 0x00001000;

const AP_TRAMPOLINE_ADDR: u64 = 0x8000;  // AP boot code loaded here

const MAX_CPUS:          usize = 64;

// =============================================================================
// State
// =============================================================================
pub struct CpuInfo {
    lapic_id:   u32,
    is_bsp:     bool,
    is_online:  bool,
}

pub let mut cpus:       [CpuInfo; 64];
pub let mut cpu_count:  usize = 0;
pub let mut bsp_id:     u32 = 0;

let mut lapic_base:     u64 = 0;
let mut ap_boot_ready:  volatile bool = false;

// =============================================================================
// LAPIC Register Access
// =============================================================================
fn lapic_read(reg: u32) -> u32 {
    let addr: *volatile u32 = cast(*volatile u32, lapic_base + cast(u64, reg));
    return addr.*;
}

fn lapic_write(reg: u32, value: u32) -> void {
    let addr: *mut volatile u32 = cast(*mut volatile u32, lapic_base + cast(u64, reg));
    addr.* = value;
}

// =============================================================================
// LAPIC Initialization
// =============================================================================
fn init_lapic() -> void {
    // Get LAPIC base from MSR
    let msr_val: u64 = hal.read_msr(LAPIC_BASE_MSR);
    lapic_base = msr_val & 0xFFFFF000;

    // Enable LAPIC: set spurious vector to 0xFF, enable bit
    lapic_write(LAPIC_SPURIOUS, 0x1FF);

    bsp_id = (lapic_read(LAPIC_ID) >> 24) & 0xFF;

    serial.print("    LAPIC base: ");
    serial.print_hex(lapic_base);
    serial.print("  BSP ID: ");
    serial.print_dec(cast(u64, bsp_id));
    serial.println("");
}

// =============================================================================
// ACPI MADT Parsing (find all LAPIC entries)
// =============================================================================
// RSDP signature: "RSD PTR " at 16-byte boundaries in 0xE0000-0xFFFFF

struct RSDP {
    signature:  [u8; 8],
    checksum:   u8,
    oem_id:     [u8; 6],
    revision:   u8,
    rsdt_addr:  u32,
}

struct SDTHeader {
    signature:  [u8; 4],
    length:     u32,
    revision:   u8,
    checksum:   u8,
    oem_id:     [u8; 6],
    oem_table:  [u8; 8],
    oem_rev:    u32,
    creator_id: u32,
    creator_rev: u32,
}

struct MADTEntry {
    type:   u8,
    length: u8,
}

struct MADTLocalApic {
    header:    MADTEntry,
    acpi_id:   u8,
    apic_id:   u8,
    flags:     u32,
}

fn find_rsdp() -> *RSDP {
    // Search EBDA and BIOS area
    let mut addr: u64 = 0xE0000;
    while addr < 0x100000 {
        let ptr: *u8 = cast(*u8, addr);
        // Check "RSD PTR " signature
        if (ptr + 0).* == 'R' && (ptr + 1).* == 'S' && (ptr + 2).* == 'D' &&
           (ptr + 3).* == ' ' && (ptr + 4).* == 'P' && (ptr + 5).* == 'T' &&
           (ptr + 6).* == 'R' && (ptr + 7).* == ' ' {
            return cast(*RSDP, addr);
        }
        addr = addr + 16;
    }
    return null;
}

fn parse_madt() -> void {
    let rsdp: *RSDP = find_rsdp();
    if rsdp == null {
        serial.println("    SMP: No ACPI RSDP found.");
        // Register BSP as only CPU
        cpus[0].lapic_id = bsp_id;
        cpus[0].is_bsp   = true;
        cpus[0].is_online = true;
        cpu_count = 1;
        return;
    }

    let rsdt: *SDTHeader = cast(*SDTHeader, cast(u64, rsdp.*.rsdt_addr));
    let entry_count: u32 = (rsdt.*.length - cast(u32, sizeof(SDTHeader))) / 4;
    let entries: *u32 = cast(*u32, cast(u64, rsdp.*.rsdt_addr) + cast(u64, sizeof(SDTHeader)));

    // Search RSDT for MADT ("APIC")
    for i in 0..entry_count {
        let header: *SDTHeader = cast(*SDTHeader, cast(u64, (entries + cast(usize, i)).*));
        let sig: *u8 = &header.*.signature[0];
        if (sig + 0).* == 'A' && (sig + 1).* == 'P' &&
           (sig + 2).* == 'I' && (sig + 3).* == 'C' {
            parse_madt_entries(header);
            return;
        }
    }

    serial.println("    SMP: No MADT found.");
    cpus[0].lapic_id = bsp_id;
    cpus[0].is_bsp   = true;
    cpus[0].is_online = true;
    cpu_count = 1;
}

fn parse_madt_entries(madt: *SDTHeader) -> void {
    let madt_end: u64 = cast(u64, madt) + cast(u64, madt.*.length);
    let mut offset: u64 = cast(u64, madt) + 44;  // Past header + LAPIC addr + flags

    cpu_count = 0;

    while offset < madt_end && cpu_count < MAX_CPUS {
        let entry: *MADTEntry = cast(*MADTEntry, offset);

        if entry.*.type == 0 {
            // Type 0 = Local APIC
            let lapic: *MADTLocalApic = cast(*MADTLocalApic, offset);
            if (lapic.*.flags & 0x01) != 0 {
                // Processor is enabled
                cpus[cpu_count].lapic_id = cast(u32, lapic.*.apic_id);
                cpus[cpu_count].is_bsp   = (cast(u32, lapic.*.apic_id) == bsp_id);
                cpus[cpu_count].is_online = cpus[cpu_count].is_bsp;
                cpu_count = cpu_count + 1;
            }
        }

        offset = offset + cast(u64, entry.*.length);
    }

    serial.print("    SMP: Found ");
    serial.print_dec(cast(u64, cpu_count));
    serial.println(" CPU(s) in MADT.");
}

// =============================================================================
// AP Startup
// =============================================================================

// Trampoline code (16-bit real mode stub that transitions to long mode)
// This is copied to AP_TRAMPOLINE_ADDR (below 1MB) before sending SIPI.
//
// The trampoline does:
//   1. Enable A20
//   2. Load the GDT
//   3. Enter protected mode
//   4. Enter long mode using existing page tables
//   5. Jump to ap_entry()
//
// See boot/ap_trampoline.asm for the actual trampoline code.

fn send_init_ipi(lapic_id: u32) -> void {
    // Send INIT IPI
    lapic_write(LAPIC_ICR_HIGH, lapic_id << 24);
    lapic_write(LAPIC_ICR_LOW, ICR_INIT | ICR_LEVEL_ASSERT);

    // Wait for delivery
    while (lapic_read(LAPIC_ICR_LOW) & ICR_DELIVERY_STATUS) != 0 {
        hal.halt();
    }
}

fn send_startup_ipi(lapic_id: u32, vector: u8) -> void {
    // Send STARTUP IPI (vector = page number of trampoline / 0x1000)
    lapic_write(LAPIC_ICR_HIGH, lapic_id << 24);
    lapic_write(LAPIC_ICR_LOW, ICR_STARTUP | cast(u32, vector));

    while (lapic_read(LAPIC_ICR_LOW) & ICR_DELIVERY_STATUS) != 0 {
        hal.halt();
    }
}

fn boot_ap(lapic_id: u32) -> void {
    ap_boot_ready = false;

    send_init_ipi(lapic_id);

    // 10ms delay (spin on PIT)
    // TODO: use PIT for accurate delay
    for i in 0..1000000 { asm volatile { "pause" : : : } }

    // Send SIPI twice (Intel recommendation)
    let vector: u8 = cast(u8, (AP_TRAMPOLINE_ADDR >> 12) & 0xFF);
    send_startup_ipi(lapic_id, vector);
    for i in 0..100000 { asm volatile { "pause" : : : } }
    send_startup_ipi(lapic_id, vector);

    // Wait for AP to signal ready
    for i in 0..10000000 {
        if ap_boot_ready {
            return;
        }
        asm volatile { "pause" : : : }
    }

    serial.print("    SMP: AP ");
    serial.print_dec(cast(u64, lapic_id));
    serial.println(" failed to start.");
}

// Called by AP trampoline after entering long mode
pub fn ap_entry() -> void {
    // Initialize this AP's LAPIC
    lapic_write(LAPIC_SPURIOUS, 0x1FF);

    let id: u32 = (lapic_read(LAPIC_ID) >> 24) & 0xFF;

    // Mark this CPU as online
    for i in 0..cpu_count {
        if cpus[i].lapic_id == id {
            cpus[i].is_online = true;
            break;
        }
    }

    ap_boot_ready = true;

    serial.print("    SMP: AP ");
    serial.print_dec(cast(u64, id));
    serial.println(" online.");

    // AP enters idle loop — scheduler will assign work
    loop {
        hal.halt();
    }
}

// =============================================================================
// Public API
// =============================================================================
pub fn init() -> void {
    init_lapic();
    parse_madt();

    serial.print("  SMP: Booting ");
    serial.print_dec(cast(u64, cpu_count));
    serial.println(" processor(s)...");

    // Boot all APs
    for i in 0..cpu_count {
        if !cpus[i].is_bsp {
            boot_ap(cpus[i].lapic_id);
        }
    }

    let mut online: usize = 0;
    for i in 0..cpu_count {
        if cpus[i].is_online {
            online = online + 1;
        }
    }

    serial.print("  SMP: ");
    serial.print_dec(cast(u64, online));
    serial.println(" processor(s) online.");
}

pub fn get_cpu_count() -> usize {
    return cpu_count;
}

pub fn lapic_eoi() -> void {
    lapic_write(LAPIC_EOI, 0);
}
