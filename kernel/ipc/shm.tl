// =============================================================================
// glowieStopper Kernel — IPC: Shared Memory
// =============================================================================
// Allows processes to share physical memory pages mapped into both
// address spaces for high-throughput communication.
// =============================================================================

module kernel.ipc.shm;

import kernel.mem.pmm;
import kernel.mem.vmm;
import kernel.mem.heap;
import kernel.proc.process;
import lib.core.mem;

// =============================================================================
// Shared Memory Region
// =============================================================================
pub struct SharedMemoryRegion {
    id:          u32,
    phys_pages:  *u64,         // Array of physical page addresses
    page_count:  usize,
    ref_count:   u32,          // Number of processes mapped
    name:        [u8; 32],
}

const MAX_SHM_REGIONS: usize = 64;
let mut regions: [*mut SharedMemoryRegion; 64];
let mut next_shm_id: u32 = 1;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    for i in 0..MAX_SHM_REGIONS {
        regions[i] = null;
    }
}

// =============================================================================
// Create Shared Memory Region
// =============================================================================

pub fn create(name: *u8, size: usize) -> u32 {
    let pages: usize = (size + pmm.PAGE_SIZE - 1) / pmm.PAGE_SIZE;

    // Allocate region descriptor
    let region: *mut SharedMemoryRegion = cast(*mut SharedMemoryRegion,
        heap.alloc(sizeof(SharedMemoryRegion)));
    if region == null {
        return 0;
    }
    mem.set(cast(*mut u8, region), 0, sizeof(SharedMemoryRegion));

    // Allocate page array
    region.*.phys_pages = cast(*u64, heap.alloc(pages * sizeof(u64)));
    if region.*.phys_pages == null {
        heap.free(cast(*mut void, region));
        return 0;
    }

    // Allocate physical pages
    for i in 0..pages {
        let page: u64 = pmm.alloc_page();
        if page == 0 {
            // Clean up on failure
            for j in 0..i {
                pmm.free_page((region.*.phys_pages + j).*);
            }
            heap.free(cast(*mut void, region.*.phys_pages));
            heap.free(cast(*mut void, region));
            return 0;
        }
        (region.*.phys_pages + i).* = page;
    }

    region.*.id = next_shm_id;
    next_shm_id = next_shm_id + 1;
    region.*.page_count = pages;
    region.*.ref_count = 0;

    // Copy name
    import lib.core.string;
    string.copy_n(&mut region.*.name[0], name, 31);

    // Store in region table
    let slot: usize = cast(usize, region.*.id) % MAX_SHM_REGIONS;
    regions[slot] = region;

    return region.*.id;
}

// =============================================================================
// Map / Unmap into Process Address Space
// =============================================================================

/// Map shared memory into the calling process. Returns virtual address.
pub fn map(shm_id: u32, vaddr: u64) -> u64 {
    let region: *mut SharedMemoryRegion = find_region(shm_id);
    if region == null {
        return 0;
    }

    let flags: u64 = vmm.PTE_PRESENT | vmm.PTE_WRITABLE | vmm.PTE_USER;

    for i in 0..region.*.page_count {
        let page_vaddr: u64 = vaddr + cast(u64, i * pmm.PAGE_SIZE);
        let page_paddr: u64 = (region.*.phys_pages + i).*;

        if !vmm.map_page(page_vaddr, page_paddr, flags) {
            // Unmap what we've done so far
            for j in 0..i {
                vmm.unmap_page(vaddr + cast(u64, j * pmm.PAGE_SIZE));
            }
            return 0;
        }
    }

    region.*.ref_count = region.*.ref_count + 1;
    return vaddr;
}

/// Unmap shared memory from a process.
pub fn unmap(shm_id: u32, vaddr: u64) -> void {
    let region: *mut SharedMemoryRegion = find_region(shm_id);
    if region == null {
        return;
    }

    for i in 0..region.*.page_count {
        vmm.unmap_page(vaddr + cast(u64, i * pmm.PAGE_SIZE));
    }

    region.*.ref_count = region.*.ref_count - 1;

    // If no more references, free the region
    if region.*.ref_count == 0 {
        destroy_region(region);
    }
}

// =============================================================================
// Internal Helpers
// =============================================================================

fn find_region(shm_id: u32) -> *mut SharedMemoryRegion {
    let slot: usize = cast(usize, shm_id) % MAX_SHM_REGIONS;
    let region: *mut SharedMemoryRegion = regions[slot];
    if region != null && region.*.id == shm_id {
        return region;
    }
    return null;
}

fn destroy_region(region: *mut SharedMemoryRegion) -> void {
    // Free physical pages
    for i in 0..region.*.page_count {
        pmm.free_page((region.*.phys_pages + i).*);
    }

    let slot: usize = cast(usize, region.*.id) % MAX_SHM_REGIONS;
    regions[slot] = null;

    heap.free(cast(*mut void, region.*.phys_pages));
    heap.free(cast(*mut void, region));
}
