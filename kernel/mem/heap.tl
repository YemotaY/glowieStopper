// =============================================================================
// glowieStopper Kernel — Kernel Heap (Slab Allocator)
// =============================================================================
// Two-tier allocator:
//   1. Slab allocator for small, fixed-size objects (16B - 2048B)
//   2. Page-granularity allocator for large allocations
//
// Slab sizes: 16, 32, 64, 128, 256, 512, 1024, 2048
// =============================================================================

module kernel.mem.heap;

import kernel.mem.pmm;
import kernel.mem.vmm;
import kernel.drivers.serial;
import lib.core.mem;

// =============================================================================
// Constants
// =============================================================================
const SLAB_CACHE_COUNT: usize = 8;
const SLAB_SIZES: [usize; 8] = [16, 32, 64, 128, 256, 512, 1024, 2048];
const PAGE_SIZE: usize = 4096;

// =============================================================================
// Slab Structures
// =============================================================================

// Free object header (embedded in free slots)
struct FreeObject {
    next: *mut FreeObject,
}

// Slab: A single page (or multiple pages) divided into equal-size objects
struct Slab {
    next:       *mut Slab,      // Next slab in the cache's slab list
    free_list:  *mut FreeObject, // Head of free object list
    obj_size:   usize,          // Size of each object
    total:      usize,          // Total objects in this slab
    used:       usize,          // Number of objects currently allocated
    page_addr:  u64,            // Physical page address of the slab data
}

// Slab Cache: Manages all slabs of a particular object size
struct SlabCache {
    partial:    *mut Slab,      // Slabs with some free objects
    full:       *mut Slab,      // Completely full slabs
    empty:      *mut Slab,      // Completely empty slabs
    obj_size:   usize,          // Object size for this cache
    slab_count: usize,          // Total number of slabs
}

// =============================================================================
// State
// =============================================================================
let mut caches: [SlabCache; 8];
let mut heap_initialized: bool = false;

// Simple metadata region for slab headers (use first allocated pages)
const SLAB_META_PAGES: usize = 4;  // 4 pages = 16KB for slab metadata
let mut slab_meta_base: u64 = 0;
let mut slab_meta_offset: usize = 0;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Allocate pages for slab metadata
    slab_meta_base = pmm.alloc_pages(SLAB_META_PAGES);
    if slab_meta_base == 0 {
        import kernel.main;
        main.panic("Heap: Failed to allocate slab metadata pages");
    }
    slab_meta_offset = 0;

    // Initialize slab caches
    for i in 0..SLAB_CACHE_COUNT {
        caches[i].partial    = null;
        caches[i].full       = null;
        caches[i].empty      = null;
        caches[i].obj_size   = SLAB_SIZES[i];
        caches[i].slab_count = 0;
    }

    heap_initialized = true;

    serial.println("    Heap: Slab allocator initialized (8 caches: 16B-2048B).");
}

// =============================================================================
// Public Allocation API
// =============================================================================

/// Allocate `size` bytes. Returns pointer or null on failure.
pub fn alloc(size: usize) -> *mut void {
    if !heap_initialized {
        return null;
    }

    if size == 0 {
        return null;
    }

    // Find appropriate slab cache
    let cache_idx: i32 = find_cache(size);
    if cache_idx >= 0 {
        return slab_alloc(&mut caches[cast(usize, cache_idx)]);
    }

    // Large allocation: round up to page boundary
    let pages: usize = (size + PAGE_SIZE - 1) / PAGE_SIZE;
    let phys: u64 = pmm.alloc_pages(pages);
    if phys == 0 {
        return null;
    }
    return cast(*mut void, phys);
}

/// Allocate and zero `count * size` bytes.
pub fn calloc(count: usize, size: usize) -> *mut void {
    let total: usize = count * size;
    let ptr: *mut void = alloc(total);
    if ptr != null {
        mem.set(cast(*mut u8, ptr), 0, total);
    }
    return ptr;
}

/// Free previously allocated memory.
pub fn free(ptr: *mut void) -> void {
    if ptr == null {
        return;
    }

    let addr: u64 = cast(u64, ptr);

    // Check if this belongs to a slab cache
    for i in 0..SLAB_CACHE_COUNT {
        if slab_owns(&caches[i], addr) {
            slab_free(&mut caches[i], ptr);
            return;
        }
    }

    // Large allocation: free the page(s)
    // For simplicity, we free one page. In production, we'd track the allocation size.
    pmm.free_page(addr & ~cast(u64, PAGE_SIZE - 1));
}

// =============================================================================
// Slab Cache Operations
// =============================================================================

fn slab_alloc(cache: *mut SlabCache) -> *mut void {
    // Try to allocate from a partial slab
    if cache.*.partial != null {
        let slab: *mut Slab = cache.*.partial;
        let obj: *mut void = cast(*mut void, slab.*.free_list);

        // Advance free list
        slab.*.free_list = slab.*.free_list.*.next;
        slab.*.used = slab.*.used + 1;

        // If slab is now full, move to full list
        if slab.*.used >= slab.*.total {
            cache.*.partial = slab.*.next;
            slab.*.next = cache.*.full;
            cache.*.full = slab;
        }

        return obj;
    }

    // Try to reuse an empty slab
    if cache.*.empty != null {
        let slab: *mut Slab = cache.*.empty;
        cache.*.empty = slab.*.next;

        // Move to partial list
        slab.*.next = cache.*.partial;
        cache.*.partial = slab;

        return slab_alloc(cache);
    }

    // Need to create a new slab
    let slab: *mut Slab = create_slab(cache.*.obj_size);
    if slab == null {
        return null;
    }

    // Add to partial list
    slab.*.next = cache.*.partial;
    cache.*.partial = slab;
    cache.*.slab_count = cache.*.slab_count + 1;

    return slab_alloc(cache);
}

fn slab_free(cache: *mut SlabCache, ptr: *mut void) -> void {
    let addr: u64 = cast(u64, ptr);

    // Find which slab this object belongs to
    // Check partial slabs
    let mut slab: *mut Slab = find_slab_in_list(cache.*.partial, addr);
    let mut was_full: bool = false;

    if slab == null {
        slab = find_slab_in_list(cache.*.full, addr);
        was_full = true;
    }

    if slab == null {
        serial.println("Heap WARNING: free() on unknown pointer");
        return;
    }

    // Add object back to free list
    let free_obj: *mut FreeObject = cast(*mut FreeObject, ptr);
    free_obj.*.next = slab.*.free_list;
    slab.*.free_list = free_obj;
    slab.*.used = slab.*.used - 1;

    // If was full, move to partial list
    if was_full {
        remove_from_list(&mut cache.*.full, slab);
        slab.*.next = cache.*.partial;
        cache.*.partial = slab;
    }

    // If now empty, move to empty list
    if slab.*.used == 0 {
        remove_from_list(&mut cache.*.partial, slab);
        slab.*.next = cache.*.empty;
        cache.*.empty = slab;
    }
}

fn slab_owns(cache: *SlabCache, addr: u64) -> bool {
    if find_slab_in_list(cache.*.partial, addr) != null { return true; }
    if find_slab_in_list(cache.*.full, addr) != null { return true; }
    if find_slab_in_list(cache.*.empty, addr) != null { return true; }
    return false;
}

// =============================================================================
// Slab Creation
// =============================================================================

fn create_slab(obj_size: usize) -> *mut Slab {
    // Allocate slab header from metadata region
    let slab: *mut Slab = alloc_slab_meta();
    if slab == null {
        return null;
    }

    // Allocate a physical page for objects
    let page: u64 = pmm.alloc_page();
    if page == 0 {
        return null;
    }

    let obj_count: usize = PAGE_SIZE / obj_size;

    slab.*.next      = null;
    slab.*.obj_size  = obj_size;
    slab.*.total     = obj_count;
    slab.*.used      = 0;
    slab.*.page_addr = page;

    // Initialize free list (chain all objects together)
    slab.*.free_list = null;
    for i in 0..obj_count {
        let obj_addr: u64 = page + cast(u64, i * obj_size);
        let free_obj: *mut FreeObject = cast(*mut FreeObject, obj_addr);
        free_obj.*.next = slab.*.free_list;
        slab.*.free_list = free_obj;
    }

    return slab;
}

fn alloc_slab_meta() -> *mut Slab {
    let needed: usize = sizeof(Slab);
    let available: usize = SLAB_META_PAGES * PAGE_SIZE - slab_meta_offset;

    if needed > available {
        // Out of metadata space — could allocate more pages here
        return null;
    }

    let ptr: *mut Slab = cast(*mut Slab, slab_meta_base + cast(u64, slab_meta_offset));
    slab_meta_offset = slab_meta_offset + needed;
    return ptr;
}

// =============================================================================
// List Helpers
// =============================================================================

fn find_slab_in_list(head: *mut Slab, addr: u64) -> *mut Slab {
    let mut slab: *mut Slab = head;
    while slab != null {
        let slab_start: u64 = slab.*.page_addr;
        let slab_end:   u64 = slab_start + cast(u64, PAGE_SIZE);
        if addr >= slab_start && addr < slab_end {
            return slab;
        }
        slab = slab.*.next;
    }
    return null;
}

fn remove_from_list(head: *mut *mut Slab, target: *mut Slab) -> void {
    if head.* == target {
        head.* = target.*.next;
        return;
    }

    let mut prev: *mut Slab = head.*;
    while prev != null && prev.*.next != target {
        prev = prev.*.next;
    }

    if prev != null {
        prev.*.next = target.*.next;
    }
}

// =============================================================================
// Cache Lookup
// =============================================================================

fn find_cache(size: usize) -> i32 {
    for i in 0..SLAB_CACHE_COUNT {
        if SLAB_SIZES[i] >= size {
            return cast(i32, i);
        }
    }
    return -1;  // Too large for slab allocator
}
