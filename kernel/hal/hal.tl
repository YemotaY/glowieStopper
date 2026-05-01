// =============================================================================
// glowieStopper Kernel — Hardware Abstraction Layer
// =============================================================================
// Provides a uniform interface over platform-specific hardware details.
// Currently only x86_64 is implemented. ARM64 and RISC-V are future targets.
//
// The HAL exposes a stable internal API that the rest of the kernel calls.
// Porting glowieStopper to a new architecture means implementing a new hal/<arch>/
// directory — no kernel-core changes needed.
// =============================================================================

module kernel.hal;

import kernel.hal.x86_64.cpu  as arch_cpu;
import kernel.hal.x86_64.io   as arch_io;
import kernel.hal.x86_64.paging as arch_paging;
import kernel.drivers.serial;

// =============================================================================
// Architecture detection (compile-time constant set by tlc)
// =============================================================================
pub const ARCH_X86_64:  u32 = 1;
pub const ARCH_ARM64:   u32 = 2;
pub const ARCH_RISCV64: u32 = 3;

pub const CURRENT_ARCH: u32 = ARCH_X86_64;

// =============================================================================
// HAL Initialization
// =============================================================================
pub fn init() -> void {
    arch_cpu.init();
    serial.println("  HAL: Platform initialized (x86_64).");
}

// =============================================================================
// Port I/O (x86-specific, abstracted)
// =============================================================================
pub fn port_out_u8(port: u16, value: u8) -> void {
    arch_io.out_u8(port, value);
}

pub fn port_out_u16(port: u16, value: u16) -> void {
    arch_io.out_u16(port, value);
}

pub fn port_out_u32(port: u16, value: u32) -> void {
    arch_io.out_u32(port, value);
}

pub fn port_in_u8(port: u16) -> u8 {
    return arch_io.in_u8(port);
}

pub fn port_in_u16(port: u16) -> u16 {
    return arch_io.in_u16(port);
}

pub fn port_in_u32(port: u16) -> u32 {
    return arch_io.in_u32(port);
}

pub fn io_wait() -> void {
    arch_io.io_wait();
}

// =============================================================================
// Interrupts
// =============================================================================
pub fn interrupts_enable() -> void {
    arch_cpu.enable_interrupts();
}

pub fn interrupts_disable() -> void {
    arch_cpu.disable_interrupts();
}

pub fn interrupts_are_enabled() -> bool {
    return arch_cpu.are_interrupts_enabled();
}

// Save flags and disable — returns opaque state for restore
pub fn interrupts_save_disable() -> u64 {
    return arch_cpu.save_and_disable_interrupts();
}

pub fn interrupts_restore(state: u64) -> void {
    arch_cpu.restore_interrupts(state);
}

// =============================================================================
// CPU Control
// =============================================================================
pub fn halt() -> void {
    arch_cpu.halt();
}

pub fn halt_loop() -> void {
    arch_cpu.halt_loop();
}

pub fn read_tsc() -> u64 {
    return arch_cpu.rdtsc();
}

pub fn get_cpu_id() -> u32 {
    return arch_cpu.get_lapic_id();
}

// =============================================================================
// Paging
// =============================================================================
pub fn invalidate_page(vaddr: u64) -> void {
    arch_paging.invlpg(vaddr);
}

pub fn flush_tlb() -> void {
    arch_paging.flush_tlb();
}

pub fn get_page_fault_address() -> u64 {
    return arch_paging.read_cr2();
}

pub fn set_page_table_root(paddr: u64) -> void {
    arch_paging.write_cr3(paddr);
}

pub fn get_page_table_root() -> u64 {
    return arch_paging.read_cr3();
}

// =============================================================================
// Memory Barriers
// =============================================================================
pub fn memory_barrier() -> void {
    arch_cpu.mfence();
}

pub fn store_barrier() -> void {
    arch_cpu.sfence();
}

pub fn load_barrier() -> void {
    arch_cpu.lfence();
}

// =============================================================================
// MSR (Model-Specific Registers)
// =============================================================================
pub fn read_msr(msr: u32) -> u64 {
    return arch_cpu.rdmsr(msr);
}

pub fn write_msr(msr: u32, value: u64) -> void {
    arch_cpu.wrmsr(msr, value);
}
