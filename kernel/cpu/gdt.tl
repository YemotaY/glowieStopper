// =============================================================================
// glowieStopper Kernel — GDT (Global Descriptor Table) for 64-bit mode
// =============================================================================
// The bootloader sets up a temporary GDT. The kernel replaces it with a
// proper GDT that includes TSS (Task State Segment) for privilege transitions.
// =============================================================================

module kernel.cpu.gdt;

import kernel.drivers.serial;

// =============================================================================
// GDT Entry Structure
// =============================================================================
struct GDTEntry {
    limit_low:    u16,
    base_low:     u16,
    base_mid:     u8,
    access:       u8,
    flags_limit:  u8,  // Flags (4 bits) + Limit high (4 bits)
    base_high:    u8,
}

// TSS Descriptor is 16 bytes in long mode (two GDT entries)
struct TSSDescriptor {
    limit_low:    u16,
    base_low:     u16,
    base_mid:     u8,
    access:       u8,
    flags_limit:  u8,
    base_high:    u8,
    base_upper:   u32,
    reserved:     u32,
}

// Task State Segment
struct TSS {
    reserved0:    u32,
    rsp0:         u64,  // Stack pointer for ring 0
    rsp1:         u64,  // Stack pointer for ring 1
    rsp2:         u64,  // Stack pointer for ring 2
    reserved1:    u64,
    ist1:         u64,  // Interrupt Stack Table entries
    ist2:         u64,
    ist3:         u64,
    ist4:         u64,
    ist5:         u64,
    ist6:         u64,
    ist7:         u64,
    reserved2:    u64,
    reserved3:    u16,
    iopb_offset:  u16,  // I/O Permission Bit Map offset
}

struct GDTPointer {
    limit:   u16,
    base:    u64,
}

// =============================================================================
// GDT Segments
// =============================================================================
const GDT_ENTRIES: usize = 7;  // null, kernel code, kernel data, user code, user data, TSS (2 entries)

const SEG_NULL:        usize = 0;
const SEG_KERNEL_CODE: usize = 1;
const SEG_KERNEL_DATA: usize = 2;
const SEG_USER_DATA:   usize = 3;
const SEG_USER_CODE:   usize = 4;
const SEG_TSS:         usize = 5;

// Selector values (segment index * 8 + RPL)
pub const KERNEL_CS: u16 = 0x08;  // SEG_KERNEL_CODE * 8
pub const KERNEL_DS: u16 = 0x10;  // SEG_KERNEL_DATA * 8
pub const USER_DS:   u16 = 0x1B;  // SEG_USER_DATA * 8 | 3
pub const USER_CS:   u16 = 0x23;  // SEG_USER_CODE * 8 | 3
pub const TSS_SEL:   u16 = 0x28;  // SEG_TSS * 8

// =============================================================================
// Static Data
// =============================================================================
let mut gdt: [GDTEntry; 7];
let mut tss: TSS;
let mut gdt_ptr: GDTPointer;

// Kernel stack for interrupt handling (16KB)
const KERNEL_STACK_SIZE: usize = 16384;
let mut kernel_stack: [u8; 16384];

// IST stacks (for NMI, double fault, etc.)
const IST_STACK_SIZE: usize = 8192;
let mut ist1_stack: [u8; 8192];  // Double fault stack
let mut ist2_stack: [u8; 8192];  // NMI stack

// =============================================================================
// GDT Entry Helpers
// =============================================================================

fn make_entry(base: u32, limit: u32, access: u8, flags: u8) -> GDTEntry {
    let entry: GDTEntry;
    entry.limit_low   = cast(u16, limit & 0xFFFF);
    entry.base_low    = cast(u16, base & 0xFFFF);
    entry.base_mid    = cast(u8, (base >> 16) & 0xFF);
    entry.access       = access;
    entry.flags_limit  = cast(u8, (flags << 4) | ((limit >> 16) & 0x0F));
    entry.base_high    = cast(u8, (base >> 24) & 0xFF);
    return entry;
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Null descriptor
    gdt[0] = make_entry(0, 0, 0, 0);

    // Kernel code segment (64-bit, ring 0)
    // Access: Present(1) DPL(00) Type(1) Exec(1) DC(0) RW(1) Accessed(0) = 0x9A
    // Flags: Granularity(1) Size(0=64bit) Long(1) = 0xA
    gdt[1] = make_entry(0, 0xFFFFF, 0x9A, 0x0A);

    // Kernel data segment (ring 0)
    // Access: 0x92 = Present, Ring 0, Data, Writable
    // Flags: 0x0C = Granularity, 32-bit (ignored in long mode for data)
    gdt[2] = make_entry(0, 0xFFFFF, 0x92, 0x0C);

    // User data segment (ring 3) — placed before user code for SYSCALL/SYSRET
    // Access: 0xF2 = Present, Ring 3, Data, Writable
    gdt[3] = make_entry(0, 0xFFFFF, 0xF2, 0x0C);

    // User code segment (64-bit, ring 3)
    // Access: 0xFA = Present, Ring 3, Code, Executable, Readable
    gdt[4] = make_entry(0, 0xFFFFF, 0xFA, 0x0A);

    // Initialize TSS
    init_tss();

    // Install TSS descriptor (occupies 2 GDT slots in 64-bit mode)
    let tss_addr: u64 = cast(u64, &tss as *void);
    let tss_limit: u32 = cast(u32, sizeof(TSS) - 1);

    gdt[5] = make_entry(
        cast(u32, tss_addr & 0xFFFFFFFF),
        tss_limit,
        0x89,   // Present, 64-bit TSS (Available)
        0x00
    );

    // Upper 32 bits of TSS base address (stored in slot 6)
    let tss_upper: *u32 = cast(*u32, &gdt[6]);
    tss_upper.* = cast(u32, (tss_addr >> 32) & 0xFFFFFFFF);
    (tss_upper + 1).* = 0;  // Reserved

    // Load GDT
    gdt_ptr.limit = cast(u16, sizeof(GDTEntry) * GDT_ENTRIES - 1);
    gdt_ptr.base  = cast(u64, &gdt[0] as *void);

    load_gdt();
    load_tss();

    serial.println("    GDT initialized with TSS.");
}

fn init_tss() -> void {
    // Zero out TSS
    let tss_bytes: *mut u8 = cast(*mut u8, &mut tss);
    for i in 0..sizeof(TSS) {
        (tss_bytes + i).* = 0;
    }

    // Set kernel stack (RSP0) — used when transitioning from ring 3 to ring 0
    tss.rsp0 = cast(u64, &kernel_stack[0] as *void) + KERNEL_STACK_SIZE;

    // Set IST entries for critical interrupts
    tss.ist1 = cast(u64, &ist1_stack[0] as *void) + IST_STACK_SIZE;
    tss.ist2 = cast(u64, &ist2_stack[0] as *void) + IST_STACK_SIZE;

    // I/O permission map offset (past end of TSS = no IOPB)
    tss.iopb_offset = cast(u16, sizeof(TSS));
}

// Assembly: Load GDT and reload segments
fn load_gdt() -> void {
    asm {
        "lgdt [rdi]"
        :
        : "D"(&gdt_ptr)
        : "memory"
    }

    // Reload code segment via far return
    asm {
        "push 0x08\n"
        "lea rax, [rip + .reload_cs]\n"
        "push rax\n"
        "retfq\n"
        ".reload_cs:\n"
        "mov ax, 0x10\n"
        "mov ds, ax\n"
        "mov es, ax\n"
        "mov fs, ax\n"
        "mov gs, ax\n"
        "mov ss, ax"
        :
        :
        : "rax", "memory"
    }
}

fn load_tss() -> void {
    asm {
        "ltr ax"
        :
        : "a"(TSS_SEL)
        :
    }
}

// Update RSP0 in TSS (called during context switch)
pub fn set_kernel_stack(stack_top: u64) -> void {
    tss.rsp0 = stack_top;
}
