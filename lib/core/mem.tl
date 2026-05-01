// =============================================================================
// glowieStopper Standard Library — Memory Operations
// =============================================================================
// Low-level memory utilities. These are the building blocks used by everything
// else: copy, set, compare, search. Implemented without any dependencies.
// =============================================================================

module lib.core.mem;

// =============================================================================
// Memory Copy
// =============================================================================
pub fn copy(dst: *mut u8, src: *u8, n: usize) -> void {
    // Fast path for 8-byte aligned copies
    let aligned: bool = (cast(u64, dst) & 7) == 0 && (cast(u64, src) & 7) == 0;

    if aligned && n >= 8 {
        let qwords: usize = n / 8;
        let d64: *mut u64 = cast(*mut u64, dst);
        let s64: *u64 = cast(*u64, src);
        for i in 0..qwords {
            (d64 + i).* = (s64 + i).*;
        }
        let remaining: usize = n % 8;
        let offset: usize = qwords * 8;
        for i in 0..remaining {
            (dst + offset + i).* = (src + offset + i).*;
        }
    } else {
        for i in 0..n {
            (dst + i).* = (src + i).*;
        }
    }
}

// Copy that handles overlapping regions
pub fn move(dst: *mut u8, src: *u8, n: usize) -> void {
    if cast(u64, dst) < cast(u64, src) {
        // Forward copy
        for i in 0..n {
            (dst + i).* = (src + i).*;
        }
    } else if cast(u64, dst) > cast(u64, src) {
        // Backward copy
        let mut i: usize = n;
        while i > 0 {
            i = i - 1;
            (dst + i).* = (src + i).*;
        }
    }
    // If dst == src, no-op
}

// =============================================================================
// Memory Set
// =============================================================================
pub fn set(dst: *mut u8, value: u8, n: usize) -> void {
    // Fast path: fill 8 bytes at a time
    if (cast(u64, dst) & 7) == 0 && n >= 8 {
        // Replicate byte across 8 bytes
        let v64: u64 = cast(u64, value);
        let fill: u64 = v64 | (v64 << 8) | (v64 << 16) | (v64 << 24) |
                         (v64 << 32) | (v64 << 40) | (v64 << 48) | (v64 << 56);

        let qwords: usize = n / 8;
        let d64: *mut u64 = cast(*mut u64, dst);
        for i in 0..qwords {
            (d64 + i).* = fill;
        }
        let remaining: usize = n % 8;
        let offset: usize = qwords * 8;
        for i in 0..remaining {
            (dst + offset + i).* = value;
        }
    } else {
        for i in 0..n {
            (dst + i).* = value;
        }
    }
}

// Zero memory
pub fn zero(dst: *mut u8, n: usize) -> void {
    set(dst, 0, n);
}

// =============================================================================
// Memory Compare
// =============================================================================
pub fn compare(a: *u8, b: *u8, n: usize) -> i32 {
    for i in 0..n {
        if (a + i).* < (b + i).* {
            return -1;
        }
        if (a + i).* > (b + i).* {
            return 1;
        }
    }
    return 0;
}

pub fn equal(a: *u8, b: *u8, n: usize) -> bool {
    return compare(a, b, n) == 0;
}

// =============================================================================
// Memory Search
// =============================================================================
pub fn find_byte(haystack: *u8, n: usize, needle: u8) -> isize {
    for i in 0..n {
        if (haystack + i).* == needle {
            return cast(isize, i);
        }
    }
    return -1;
}

// =============================================================================
// Alignment Utilities
// =============================================================================
pub fn align_up(value: usize, alignment: usize) -> usize {
    return (value + alignment - 1) & ~(alignment - 1);
}

pub fn align_down(value: usize, alignment: usize) -> usize {
    return value & ~(alignment - 1);
}

pub fn is_aligned(value: usize, alignment: usize) -> bool {
    return (value & (alignment - 1)) == 0;
}

// =============================================================================
// Swap
// =============================================================================
pub fn swap(a: *mut u8, b: *mut u8, n: usize) -> void {
    for i in 0..n {
        let tmp: u8 = (a + i).*;
        (a + i).* = (b + i).*;
        (b + i).* = tmp;
    }
}
