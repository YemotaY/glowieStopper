// =============================================================================
// glowieStopper HAL — x86_64 Paging Operations
// =============================================================================

module kernel.hal.x86_64.paging;

// Invalidate a single TLB entry
pub fn invlpg(vaddr: u64) -> void {
    asm volatile {
        "invlpg [%0]"
        :
        : "r"(vaddr)
        : "memory"
    }
}

// Full TLB flush by reloading CR3
pub fn flush_tlb() -> void {
    let cr3: u64 = read_cr3();
    write_cr3(cr3);
}

// Read CR2 (page fault linear address)
pub fn read_cr2() -> u64 {
    let val: u64;
    asm volatile {
        "mov %0, cr2"
        : "=r"(val)
        :
        :
    }
    return val;
}

// Read CR3 (page table base register)
pub fn read_cr3() -> u64 {
    let val: u64;
    asm volatile {
        "mov %0, cr3"
        : "=r"(val)
        :
        :
    }
    return val;
}

// Write CR3 (switch page tables, flushes TLB)
pub fn write_cr3(val: u64) -> void {
    asm volatile {
        "mov cr3, %0"
        :
        : "r"(val)
        : "memory"
    }
}
