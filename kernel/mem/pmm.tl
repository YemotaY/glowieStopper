// =============================================================================
// glowieStopper Kernel — Physical Memory Manager (PMM)
// =============================================================================
// Bitmap-based physical page allocator.
// Each bit represents one 4KB page:  0 = free, 1 = used.
// Supports allocating single pages and contiguous page ranges.
// =============================================================================

module kernel.mem.pmm;

import kernel.drivers.serial;
import kernel.main;
import lib.core.mem;

// =============================================================================
// Constants
// =============================================================================
pub const PAGE_SIZE:  usize = 4096;
const PAGE_SHIFT: usize = 12;

// Maximum supported physical memory: 4GB
// 4GB / 4KB = 1,048,576 pages
// 1,048,576 / 8 = 131,072 bytes for bitmap
const MAX_PAGES:   usize = 1048576;
const BITMAP_SIZE: usize = 131072;

// =============================================================================
// State
// =============================================================================
let mut bitmap: [u8; 131072];
let mut total_pages: usize = 0;
let mut used_pages:  usize = 0;
let mut highest_page: usize = 0;

// Memory regions from E820 (copied during init)
const MAX_REGIONS: usize = 64;
struct MemRegion {
    base:   u64,
    length: u64,
    type:   u32,
}
let mut regions: [MemRegion; 64];
let mut region_count: usize = 0;

const MEM_AVAILABLE: u32 = 1;

// =============================================================================
// Initialization
// =============================================================================
pub fn init(memory_map: *main.MemoryMapEntry, entry_count: u64) -> void {
    let count: usize = cast(usize, entry_count);

    // Mark all pages as used initially
    mem.set(&mut bitmap[0], 0xFF, BITMAP_SIZE);
    used_pages = MAX_PAGES;

    // Parse memory map and free available regions
    for i in 0..count {
        let entry: *main.MemoryMapEntry = memory_map + i;

        // Copy to our region list
        if region_count < MAX_REGIONS {
            regions[region_count].base   = entry.*.base;
            regions[region_count].length = entry.*.length;
            regions[region_count].type   = entry.*.type;
            region_count = region_count + 1;
        }

        if entry.*.type == MEM_AVAILABLE {
            let base: u64 = align_up_64(entry.*.base, PAGE_SIZE);
            let end:  u64 = align_down_64(entry.*.base + entry.*.length, PAGE_SIZE);

            if end > base {
                free_range(base, cast(usize, (end - base) / cast(u64, PAGE_SIZE)));
            }
        }
    }

    // Reserve first 1MB (BIOS, VGA, bootloader)
    reserve_range(0, 256);  // 256 pages = 1MB

    // Reserve kernel memory (1MB - 2MB)
    reserve_range(0x100000, 256);  // 256 pages = 1MB for kernel

    // Calculate statistics
    total_pages = 0;
    for i in 0..highest_page {
        if !is_page_used(i) {
            total_pages = total_pages + 1;
        }
    }

    serial.print("    PMM: ");
    serial.print_dec(total_pages);
    serial.print(" free pages (");
    serial.print_dec(total_pages * PAGE_SIZE / 1024 / 1024);
    serial.println(" MB)");
}

// =============================================================================
// Allocate / Free Single Pages
// =============================================================================

/// Allocate a single physical page. Returns physical address or 0 on failure.
pub fn alloc_page() -> u64 {
    for i in 0..BITMAP_SIZE {
        if bitmap[i] != 0xFF {
            // Found a byte with at least one free bit
            for bit in 0..8 {
                if (bitmap[i] & (1 << cast(u8, bit))) == 0 {
                    // Mark as used
                    bitmap[i] = bitmap[i] | (1 << cast(u8, bit));
                    used_pages = used_pages + 1;

                    let page_index: usize = i * 8 + bit;
                    return cast(u64, page_index) << PAGE_SHIFT;
                }
            }
        }
    }
    return 0;  // Out of memory
}

/// Free a single physical page by its address.
pub fn free_page(addr: u64) -> void {
    let page_index: usize = cast(usize, addr >> PAGE_SHIFT);
    if page_index >= MAX_PAGES {
        return;
    }

    let byte_idx: usize = page_index / 8;
    let bit_idx:  u8    = cast(u8, page_index % 8);

    // Check double-free
    if (bitmap[byte_idx] & (1 << bit_idx)) == 0 {
        serial.println("PMM WARNING: Double free detected!");
        return;
    }

    bitmap[byte_idx] = bitmap[byte_idx] & ~(1 << bit_idx);
    used_pages = used_pages - 1;
}

// =============================================================================
// Contiguous Page Allocation
// =============================================================================

/// Allocate N contiguous physical pages. Returns base address or 0 on failure.
pub fn alloc_pages(count: usize) -> u64 {
    if count == 0 {
        return 0;
    }
    if count == 1 {
        return alloc_page();
    }

    // Linear scan for contiguous free pages
    let mut start: usize = 0;
    let mut found: usize = 0;

    for i in 0..(highest_page + 1) {
        if is_page_used(i) {
            found = 0;
            start = i + 1;
        } else {
            found = found + 1;
            if found >= count {
                // Mark all pages as used
                for j in 0..count {
                    mark_used(start + j);
                }
                return cast(u64, start) << PAGE_SHIFT;
            }
        }
    }

    return 0;  // Not enough contiguous memory
}

/// Free N contiguous physical pages starting at addr.
pub fn free_pages(addr: u64, count: usize) -> void {
    let base_page: usize = cast(usize, addr >> PAGE_SHIFT);
    for i in 0..count {
        free_page(cast(u64, (base_page + i)) << PAGE_SHIFT);
    }
}

// =============================================================================
// Query Functions
// =============================================================================

pub fn get_free_pages() -> usize {
    return total_pages - used_pages;
}

pub fn get_total_pages() -> usize {
    return total_pages;
}

pub fn get_used_pages() -> usize {
    return used_pages;
}

// =============================================================================
// Internal Helpers
// =============================================================================

fn is_page_used(page_index: usize) -> bool {
    if page_index >= MAX_PAGES {
        return true;
    }
    let byte_idx: usize = page_index / 8;
    let bit_idx:  u8    = cast(u8, page_index % 8);
    return (bitmap[byte_idx] & (1 << bit_idx)) != 0;
}

fn mark_used(page_index: usize) -> void {
    if page_index >= MAX_PAGES {
        return;
    }
    let byte_idx: usize = page_index / 8;
    let bit_idx:  u8    = cast(u8, page_index % 8);
    bitmap[byte_idx] = bitmap[byte_idx] | (1 << bit_idx);
    used_pages = used_pages + 1;
}

fn mark_free(page_index: usize) -> void {
    if page_index >= MAX_PAGES {
        return;
    }
    let byte_idx: usize = page_index / 8;
    let bit_idx:  u8    = cast(u8, page_index % 8);
    bitmap[byte_idx] = bitmap[byte_idx] & ~(1 << bit_idx);
    if page_index > highest_page {
        highest_page = page_index;
    }
}

fn free_range(base: u64, page_count: usize) -> void {
    let start_page: usize = cast(usize, base >> PAGE_SHIFT);
    for i in 0..page_count {
        mark_free(start_page + i);
    }
}

fn reserve_range(base: u64, page_count: usize) -> void {
    let start_page: usize = cast(usize, base >> PAGE_SHIFT);
    for i in 0..page_count {
        mark_used(start_page + i);
    }
}

fn align_up_64(value: u64, align: usize) -> u64 {
    let a: u64 = cast(u64, align);
    return (value + a - 1) & ~(a - 1);
}

fn align_down_64(value: u64, align: usize) -> u64 {
    let a: u64 = cast(u64, align);
    return value & ~(a - 1);
}
