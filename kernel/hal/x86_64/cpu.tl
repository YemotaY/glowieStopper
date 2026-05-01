// =============================================================================
// glowieStopper HAL — x86_64 CPU Operations
// =============================================================================

module kernel.hal.x86_64.cpu;

pub fn init() -> void {
    // Detect CPU features via CPUID
    detect_features();
}

// =============================================================================
// Interrupt Control
// =============================================================================
pub fn enable_interrupts() -> void {
    asm volatile { "sti" : : : "memory" }
}

pub fn disable_interrupts() -> void {
    asm volatile { "cli" : : : "memory" }
}

pub fn are_interrupts_enabled() -> bool {
    let flags: u64;
    asm volatile {
        "pushfq"
        "pop %0"
        : "=r"(flags)
        :
        : "memory"
    }
    return (flags & 0x200) != 0;  // IF flag
}

pub fn save_and_disable_interrupts() -> u64 {
    let flags: u64;
    asm volatile {
        "pushfq"
        "pop %0"
        "cli"
        : "=r"(flags)
        :
        : "memory"
    }
    return flags;
}

pub fn restore_interrupts(flags: u64) -> void {
    if (flags & 0x200) != 0 {
        enable_interrupts();
    }
}

// =============================================================================
// CPU Control
// =============================================================================
pub fn halt() -> void {
    asm volatile { "hlt" : : : "memory" }
}

pub fn halt_loop() -> void {
    loop {
        asm volatile { "cli; hlt" : : : "memory" }
    }
}

pub fn rdtsc() -> u64 {
    let lo: u32;
    let hi: u32;
    asm volatile {
        "rdtsc"
        : "=a"(lo), "=d"(hi)
        :
        :
    }
    return (cast(u64, hi) << 32) | cast(u64, lo);
}

// =============================================================================
// Memory Barriers
// =============================================================================
pub fn mfence() -> void {
    asm volatile { "mfence" : : : "memory" }
}

pub fn sfence() -> void {
    asm volatile { "sfence" : : : "memory" }
}

pub fn lfence() -> void {
    asm volatile { "lfence" : : : "memory" }
}

// =============================================================================
// MSR Access
// =============================================================================
pub fn rdmsr(msr: u32) -> u64 {
    let lo: u32;
    let hi: u32;
    asm volatile {
        "rdmsr"
        : "=a"(lo), "=d"(hi)
        : "c"(msr)
        :
    }
    return (cast(u64, hi) << 32) | cast(u64, lo);
}

pub fn wrmsr(msr: u32, value: u64) -> void {
    let lo: u32 = cast(u32, value & 0xFFFFFFFF);
    let hi: u32 = cast(u32, value >> 32);
    asm volatile {
        "wrmsr"
        :
        : "c"(msr), "a"(lo), "d"(hi)
        :
    }
}

// =============================================================================
// CPUID
// =============================================================================
pub struct CpuidResult {
    eax: u32,
    ebx: u32,
    ecx: u32,
    edx: u32,
}

pub fn cpuid(leaf: u32, subleaf: u32) -> CpuidResult {
    let mut result: CpuidResult;
    asm volatile {
        "cpuid"
        : "=a"(result.eax), "=b"(result.ebx), "=c"(result.ecx), "=d"(result.edx)
        : "a"(leaf), "c"(subleaf)
        :
    }
    return result;
}

// =============================================================================
// LAPIC ID (for SMP)
// =============================================================================
pub fn get_lapic_id() -> u32 {
    let result: CpuidResult = cpuid(1, 0);
    return (result.ebx >> 24) & 0xFF;
}

// =============================================================================
// Feature Detection
// =============================================================================
pub let mut has_sse:    bool = false;
pub let mut has_sse2:   bool = false;
pub let mut has_avx:    bool = false;
pub let mut has_apic:   bool = false;
pub let mut has_x2apic: bool = false;
pub let mut has_tsc:    bool = false;

fn detect_features() -> void {
    let result: CpuidResult = cpuid(1, 0);

    has_sse    = (result.edx & (1 << 25)) != 0;
    has_sse2   = (result.edx & (1 << 26)) != 0;
    has_apic   = (result.edx & (1 << 9))  != 0;
    has_tsc    = (result.edx & (1 << 4))  != 0;
    has_avx    = (result.ecx & (1 << 28)) != 0;
    has_x2apic = (result.ecx & (1 << 21)) != 0;
}

// =============================================================================
// Control Register Access
// =============================================================================
pub fn read_cr0() -> u64 {
    let val: u64;
    asm volatile { "mov %0, cr0" : "=r"(val) : : }
    return val;
}

pub fn write_cr0(val: u64) -> void {
    asm volatile { "mov cr0, %0" : : "r"(val) : }
}

pub fn read_cr4() -> u64 {
    let val: u64;
    asm volatile { "mov %0, cr4" : "=r"(val) : : }
    return val;
}

pub fn write_cr4(val: u64) -> void {
    asm volatile { "mov cr4, %0" : : "r"(val) : }
}
