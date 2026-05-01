// =============================================================================
// glowieStopper — Ring-3 Userspace Boundary
// =============================================================================
// Sets up the SYSCALL/SYSRET fast-path and the IST (interrupt stack table)
// so that the kernel is *mechanically* isolated from userspace:
//
//   - Userspace code runs in ring 3. CPL=3. It cannot execute privileged
//     instructions (CLI/STI/IN/OUT/LGDT/LIDT/MOV CRn/etc.). The CPU
//     generates a #GP fault if it tries.
//   - User pages are marked User-accessible (bit 2 in every PTE on the
//     path). Kernel pages never have the U bit set, so userspace cannot
//     even observe them. Kernel code pages are also marked No-Execute
//     from userspace (SMEP/SMAP enforce this hardware-assisted).
//   - SYSCALL entry switches to a kernel-only stack using swapgs. The
//     kernel never dereferences a user pointer without an explicit
//     copy_from_user routine that guards page faults.
//
// This file is the plumbing. Enforcement is spread across mem/vmm.tl
// (page permissions), cpu/idt.tl (GP/PF handlers), and syscall/dispatch.tl.
// =============================================================================

module kernel.security.ring3;

import kernel.hal.x86_64.cpu;
import kernel.hal.x86_64.paging;
import kernel.drivers.serial;

// ─── Model-Specific Registers ──────────────────────────────────────────────
const MSR_EFER:      u32 = 0xC0000080;
const MSR_STAR:      u32 = 0xC0000081;
const MSR_LSTAR:     u32 = 0xC0000082;
const MSR_CSTAR:     u32 = 0xC0000083;
const MSR_SFMASK:    u32 = 0xC0000084;
const MSR_KERNEL_GS: u32 = 0xC0000102;

const EFER_SCE:  u64 = 0x0001;   // SYSCALL enable
const EFER_NXE:  u64 = 0x0800;   // NX-bit enable
const EFER_LME:  u64 = 0x0100;   // Long mode enable

const CR0_WP:   u64 = 0x00010000;       // write-protect in kernel mode
const CR4_SMEP: u64 = 0x00100000;       // supervisor mode exec prevention
const CR4_SMAP: u64 = 0x00200000;       // supervisor mode access prevention
const CR4_OSFX: u64 = 0x00000200;

// GDT selectors — must match kernel/cpu/gdt.tl layout.
// Kernel CS:DS = 0x08, 0x10
// User   CS:DS = 0x23, 0x1B (DPL=3 + RPL=3)
const SEL_KERNEL_CS: u16 = 0x08;
const SEL_KERNEL_DS: u16 = 0x10;
const SEL_USER_CS:   u16 = 0x23;
const SEL_USER_DS:   u16 = 0x1B;

// ─── The low-level SYSCALL entry stub (implemented in ASM) ─────────────────
// See kernel/security/syscall_entry.asm: it saves registers, swapgs, loads
// the kernel stack from the TSS, and calls into syscall_dispatch_rs.
extern "asm" fn syscall_entry_asm() -> void;

// ─── Public: enable CPU-enforced isolation ─────────────────────────────────
pub fn init() -> void {
    serial.println("  Enabling ring-3 boundary & SMEP/SMAP...");

    // 1. Turn on NX in EFER so kernel can mark user pages NX (defence in depth).
    let mut efer: u64 = cpu.rdmsr(MSR_EFER);
    efer = efer | EFER_SCE | EFER_NXE;
    cpu.wrmsr(MSR_EFER, efer);

    // 2. STAR: segments used on SYSCALL/SYSRET.
    //    [63:48] user CS base  — SYSRET uses (user_base + 16) for SS
    //    [47:32] kernel CS     — SYSCALL uses (kernel_base + 8) for SS
    let star: u64 =
          (cast(u64, SEL_USER_CS - 16) << 48)   // user CS on SYSRET
        | (cast(u64, SEL_KERNEL_CS)    << 32);  // kernel CS on SYSCALL
    cpu.wrmsr(MSR_STAR, star);

    // 3. LSTAR: RIP of the kernel SYSCALL entry point.
    cpu.wrmsr(MSR_LSTAR, cast(u64, syscall_entry_asm));

    // 4. SFMASK: RFLAGS bits to clear on SYSCALL. Clear IF, TF, DF and anything
    //    a malicious userspace could set to confuse the kernel.
    const RFLAGS_IF: u64 = 0x0200;
    const RFLAGS_TF: u64 = 0x0100;
    const RFLAGS_DF: u64 = 0x0400;
    const RFLAGS_AC: u64 = 0x40000;
    cpu.wrmsr(MSR_SFMASK, RFLAGS_IF | RFLAGS_TF | RFLAGS_DF | RFLAGS_AC);

    // 5. Enable SMEP + SMAP + write protect.
    let mut cr0: u64 = cpu.read_cr0();
    cr0 = cr0 | CR0_WP;                  // CPU faults if kernel writes RO user page
    cpu.write_cr0(cr0);

    let mut cr4: u64 = cpu.read_cr4();
    // SMEP: supervisor cannot execute user pages (stops ret-to-user).
    // SMAP: supervisor cannot read/write user pages without stac/clac.
    cr4 = cr4 | CR4_SMEP | CR4_SMAP | CR4_OSFX;
    cpu.write_cr4(cr4);

    serial.println("    ring-3 boundary up (SMEP+SMAP+NX enabled)");
}

// ─── User pointer validation ───────────────────────────────────────────────
// Any syscall that takes a user pointer MUST go through these helpers.
// They:
//   1. Check the address is in the user half (bit 63 clear on x86_64 canonical layout).
//   2. Check the range does not wrap.
//   3. Optionally walk the page tables to confirm the page is User-accessible.
//
// Between start and end of the copy, we wrap with stac/clac so SMAP lets us
// touch user memory briefly. Any page fault during the copy is caught by the
// #PF handler and returned as -EFAULT rather than crashing the kernel.
// =============================================================================

const USER_MAX: u64 = 0x00007FFFFFFFFFFF;   // canonical user half top

pub fn is_user_range(ptr: u64, len: u64) -> bool {
    if len == 0 { return true; }
    if ptr > USER_MAX { return false; }
    let end: u64 = ptr + len;
    if end < ptr { return false; }           // overflow
    if end > USER_MAX { return false; }
    return true;
}

pub fn copy_from_user(dst: *mut u8, user_src: *u8, len: usize) -> i64 {
    if !is_user_range(cast(u64, user_src), cast(u64, len)) { return -14; } // EFAULT
    cpu.stac();
    for i in 0..len { dst[i] = user_src[i]; }
    cpu.clac();
    return cast(i64, len);
}

pub fn copy_to_user(user_dst: *mut u8, src: *u8, len: usize) -> i64 {
    if !is_user_range(cast(u64, user_dst), cast(u64, len)) { return -14; }
    cpu.stac();
    for i in 0..len { user_dst[i] = src[i]; }
    cpu.clac();
    return cast(i64, len);
}

// Copy a NUL-terminated user string with a hard cap.
pub fn copy_str_from_user(dst: *mut u8, user_src: *u8, max_len: usize) -> i64 {
    if max_len == 0 { return 0; }
    if !is_user_range(cast(u64, user_src), cast(u64, max_len)) { return -14; }
    cpu.stac();
    let mut i: usize = 0;
    while i < max_len {
        let c: u8 = user_src[i];
        dst[i] = c;
        if c == 0 { cpu.clac(); return cast(i64, i); }
        i = i + 1;
    }
    cpu.clac();
    return -36;  // ENAMETOOLONG
}
