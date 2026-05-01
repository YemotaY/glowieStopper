// =============================================================================
// glowieStopper Kernel — Virtual Memory Manager (VMM)
// =============================================================================
// 4-level paging for x86_64:
//   PML4 → PDPT → PD → PT → Physical Page
//
// Virtual address layout:
//   0x0000_0000_0000_0000 - 0x0000_7FFF_FFFF_FFFF : User space (128 TB)
//   0xFFFF_8000_0000_0000 - 0xFFFF_FFFF_FFFF_FFFF : Kernel space (128 TB)
//
// Kernel space mapping:
//   0xFFFF_8000_0000_0000 : Direct physical memory map (first 4GB identity mapped)
//   0xFFFF_FFFF_8000_0000 : Kernel code/data (higher-half kernel)
//   0xFFFF_FFFF_C000_0000 : Kernel heap
// =============================================================================

module kernel.mem.vmm;

import kernel.mem.pmm;
import kernel.drivers.serial;
import lib.core.mem;

// =============================================================================
// Constants
// =============================================================================
const PAGE_SIZE:     usize = 4096;
const ENTRIES_PER_TABLE: usize = 512;

// Page table entry flags
pub const PTE_PRESENT:   u64 = 1 << 0;
pub const PTE_WRITABLE:  u64 = 1 << 1;
pub const PTE_USER:      u64 = 1 << 2;
pub const PTE_WRITETHROUGH: u64 = 1 << 3;
pub const PTE_NOCACHE:   u64 = 1 << 4;
pub const PTE_ACCESSED:  u64 = 1 << 5;
pub const PTE_DIRTY:     u64 = 1 << 6;
pub const PTE_HUGE:      u64 = 1 << 7;  // 2MB page in PD, 1GB page in PDPT
pub const PTE_GLOBAL:    u64 = 1 << 8;
pub const PTE_NX:        u64 = 1 << 63; // No-Execute

const ADDR_MASK: u64 = 0x000FFFFFFFFFF000;

// Virtual address space regions
pub const KERNEL_BASE:    u64 = 0xFFFF800000000000;
pub const KERNEL_HEAP:    u64 = 0xFFFFFFFFC0000000;
pub const PHYS_MAP_BASE:  u64 = 0xFFFF800000000000;

// =============================================================================
// Page Table Types
// =============================================================================
struct PageTable {
    entries: [u64; 512],
}

// =============================================================================
// State
// =============================================================================
let mut kernel_pml4: *mut PageTable = null;

// =============================================================================
// Address Decomposition
// =============================================================================
fn pml4_index(vaddr: u64) -> usize {
    return cast(usize, (vaddr >> 39) & 0x1FF);
}

fn pdpt_index(vaddr: u64) -> usize {
    return cast(usize, (vaddr >> 30) & 0x1FF);
}

fn pd_index(vaddr: u64) -> usize {
    return cast(usize, (vaddr >> 21) & 0x1FF);
}

fn pt_index(vaddr: u64) -> usize {
    return cast(usize, (vaddr >> 12) & 0x1FF);
}

fn page_offset(vaddr: u64) -> usize {
    return cast(usize, vaddr & 0xFFF);
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Allocate PML4
    let pml4_phys: u64 = pmm.alloc_page();
    if pml4_phys == 0 {
        import kernel.main;
        main.panic("VMM: Failed to allocate PML4");
    }

    kernel_pml4 = cast(*mut PageTable, pml4_phys);

    // Zero out PML4
    mem.set(cast(*mut u8, kernel_pml4), 0, PAGE_SIZE);

    // Identity-map first 4GB (for kernel direct access)
    // Using 2MB huge pages for efficiency
    identity_map_range(0, 0x100000000, PTE_PRESENT | PTE_WRITABLE | PTE_GLOBAL);

    // Map kernel higher-half
    // The kernel is loaded at physical 0x100000, mapped to 0xFFFFFFFF80100000
    map_kernel_higher_half();

    // Load our new page table
    load_pml4(pml4_phys);

    serial.println("    VMM: Page tables initialized (4-level, 4GB identity mapped).");
}

// =============================================================================
// Page Mapping
// =============================================================================

/// Map a single 4KB page: virtual_addr → physical_addr with given flags.
pub fn map_page(vaddr: u64, paddr: u64, flags: u64) -> bool {
    let pml4_idx: usize = pml4_index(vaddr);
    let pdpt_idx: usize = pdpt_index(vaddr);
    let pd_idx:   usize = pd_index(vaddr);
    let pt_idx:   usize = pt_index(vaddr);

    // Get or create PDPT
    let pdpt: *mut PageTable = get_or_create_table(kernel_pml4, pml4_idx, flags);
    if pdpt == null { return false; }

    // Get or create PD
    let pd: *mut PageTable = get_or_create_table(pdpt, pdpt_idx, flags);
    if pd == null { return false; }

    // Get or create PT
    let pt: *mut PageTable = get_or_create_table(pd, pd_idx, flags);
    if pt == null { return false; }

    // Set page table entry
    pt.*.entries[pt_idx] = (paddr & ADDR_MASK) | (flags & 0xFFF) | PTE_PRESENT;

    // Invalidate TLB for this address
    invlpg(vaddr);

    return true;
}

/// Unmap a single 4KB page.
pub fn unmap_page(vaddr: u64) -> void {
    let pml4_idx: usize = pml4_index(vaddr);
    let pdpt_idx: usize = pdpt_index(vaddr);
    let pd_idx:   usize = pd_index(vaddr);
    let pt_idx:   usize = pt_index(vaddr);

    // Walk page tables
    let pdpt: *mut PageTable = get_table(kernel_pml4, pml4_idx);
    if pdpt == null { return; }

    let pd: *mut PageTable = get_table(pdpt, pdpt_idx);
    if pd == null { return; }

    let pt: *mut PageTable = get_table(pd, pd_idx);
    if pt == null { return; }

    // Clear entry
    pt.*.entries[pt_idx] = 0;
    invlpg(vaddr);
}

/// Translate virtual address to physical address. Returns 0 on failure.
pub fn virt_to_phys(vaddr: u64) -> u64 {
    let pml4_idx: usize = pml4_index(vaddr);
    let pdpt_idx: usize = pdpt_index(vaddr);
    let pd_idx:   usize = pd_index(vaddr);
    let pt_idx:   usize = pt_index(vaddr);

    let pdpt: *mut PageTable = get_table(kernel_pml4, pml4_idx);
    if pdpt == null { return 0; }

    let pd: *mut PageTable = get_table(pdpt, pdpt_idx);
    if pd == null { return 0; }

    // Check for 2MB huge page
    if (pd.*.entries[pd_idx] & PTE_HUGE) != 0 {
        return (pd.*.entries[pd_idx] & 0x000FFFFFFFE00000) | (vaddr & 0x1FFFFF);
    }

    let pt: *mut PageTable = get_table(pd, pd_idx);
    if pt == null { return 0; }

    if (pt.*.entries[pt_idx] & PTE_PRESENT) == 0 {
        return 0;
    }

    return (pt.*.entries[pt_idx] & ADDR_MASK) | cast(u64, page_offset(vaddr));
}

// =============================================================================
// Map Range (for contiguous mappings)
// =============================================================================

pub fn map_range(vaddr_start: u64, paddr_start: u64, size: usize, flags: u64) -> bool {
    let pages: usize = (size + PAGE_SIZE - 1) / PAGE_SIZE;
    for i in 0..pages {
        let offset: u64 = cast(u64, i * PAGE_SIZE);
        if !map_page(vaddr_start + offset, paddr_start + offset, flags) {
            return false;
        }
    }
    return true;
}

// =============================================================================
// Create User Address Space
// =============================================================================

pub fn create_address_space() -> u64 {
    // Allocate a new PML4
    let pml4_phys: u64 = pmm.alloc_page();
    if pml4_phys == 0 {
        return 0;
    }

    let new_pml4: *mut PageTable = cast(*mut PageTable, pml4_phys);
    mem.set(cast(*mut u8, new_pml4), 0, PAGE_SIZE);

    // Copy kernel mappings (upper half) from kernel PML4
    for i in 256..512 {
        new_pml4.*.entries[i] = kernel_pml4.*.entries[i];
    }

    return pml4_phys;
}

pub fn switch_address_space(pml4_phys: u64) -> void {
    load_pml4(pml4_phys);
}

// =============================================================================
// Internal Helpers
// =============================================================================

fn identity_map_range(start: u64, end: u64, flags: u64) -> void {
    // Use 2MB huge pages for efficiency
    let mut addr: u64 = start;
    while addr < end {
        let pml4_idx: usize = pml4_index(addr);
        let pdpt_idx: usize = pdpt_index(addr);
        let pd_idx:   usize = pd_index(addr);

        let pdpt: *mut PageTable = get_or_create_table(kernel_pml4, pml4_idx, flags);
        let pd:   *mut PageTable = get_or_create_table(pdpt, pdpt_idx, flags);

        // Set 2MB huge page
        pd.*.entries[pd_idx] = (addr & 0x000FFFFFFFE00000) | flags | PTE_HUGE | PTE_PRESENT;

        addr = addr + 0x200000;  // 2MB
    }
}

fn map_kernel_higher_half() -> void {
    // Map first 16MB of physical memory to higher half for kernel
    // Physical 0x0 → Virtual 0xFFFF800000000000
    // This is already covered by identity mapping for now
    // Will be refined when we move the kernel to higher-half
}

fn get_or_create_table(parent: *mut PageTable, index: usize, flags: u64) -> *mut PageTable {
    if (parent.*.entries[index] & PTE_PRESENT) != 0 {
        // Table exists, return it
        return cast(*mut PageTable, parent.*.entries[index] & ADDR_MASK);
    }

    // Allocate new table
    let new_table_phys: u64 = pmm.alloc_page();
    if new_table_phys == 0 {
        return null;
    }

    // Zero it out
    let table: *mut PageTable = cast(*mut PageTable, new_table_phys);
    mem.set(cast(*mut u8, table), 0, PAGE_SIZE);

    // Install in parent
    parent.*.entries[index] = new_table_phys | PTE_PRESENT | PTE_WRITABLE | (flags & PTE_USER);

    return table;
}

fn get_table(parent: *mut PageTable, index: usize) -> *mut PageTable {
    if (parent.*.entries[index] & PTE_PRESENT) == 0 {
        return null;
    }
    return cast(*mut PageTable, parent.*.entries[index] & ADDR_MASK);
}

fn load_pml4(pml4_phys: u64) -> void {
    asm {
        "mov cr3, rdi"
        :
        : "D"(pml4_phys)
        : "memory"
    }
}

fn invlpg(vaddr: u64) -> void {
    asm {
        "invlpg [rdi]"
        :
        : "D"(vaddr)
        : "memory"
    }
}
