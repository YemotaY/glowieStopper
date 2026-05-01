// =============================================================================
// glowieStopper Standard Library — Core Types
// =============================================================================
// Fundamental type definitions and constants used throughout glowieStopper.
// =============================================================================

module lib.core.types;

// =============================================================================
// Boolean
// =============================================================================
pub const TRUE:  bool = true;
pub const FALSE: bool = false;

// =============================================================================
// Integer Limits
// =============================================================================
pub const U8_MAX:  u8  = 0xFF;
pub const U16_MAX: u16 = 0xFFFF;
pub const U32_MAX: u32 = 0xFFFFFFFF;
pub const U64_MAX: u64 = 0xFFFFFFFFFFFFFFFF;

pub const I8_MIN:  i8  = -128;
pub const I8_MAX:  i8  = 127;
pub const I16_MIN: i16 = -32768;
pub const I16_MAX: i16 = 32767;
pub const I32_MIN: i32 = -2147483648;
pub const I32_MAX: i32 = 2147483647;
pub const I64_MIN: i64 = -9223372036854775808;
pub const I64_MAX: i64 = 9223372036854775807;

pub const USIZE_MAX: usize = 0xFFFFFFFFFFFFFFFF;  // 64-bit

// =============================================================================
// Null Pointer
// =============================================================================
pub const NULL: *void = cast(*void, 0);

// =============================================================================
// Size Constants
// =============================================================================
pub const PAGE_SIZE:  usize = 4096;
pub const CACHE_LINE: usize = 64;

// =============================================================================
// Result Type (for error handling)
// =============================================================================
pub enum Result<T> {
    Ok(T),
    Err(i32),
}

// =============================================================================
// Option Type
// =============================================================================
pub enum Option<T> {
    Some(T),
    None,
}

// =============================================================================
// Pair / Tuple
// =============================================================================
pub struct Pair<A, B> {
    first:  A,
    second: B,
}

// =============================================================================
// Ordering (for comparison results)
// =============================================================================
pub enum Ordering {
    Less,
    Equal,
    Greater,
}

// =============================================================================
// Range (for iteration)
// =============================================================================
pub struct Range {
    start: usize,
    end:   usize,
}

impl Range {
    pub fn contains(self: *Range, value: usize) -> bool {
        return value >= self.*.start && value < self.*.end;
    }

    pub fn len(self: *Range) -> usize {
        if self.*.end > self.*.start {
            return self.*.end - self.*.start;
        }
        return 0;
    }
}

// =============================================================================
// Slice (fat pointer: pointer + length)
// =============================================================================
pub struct Slice<T> {
    ptr: *T,
    len: usize,
}

impl Slice<T> {
    pub fn get(self: *Slice<T>, index: usize) -> *T {
        // Bounds check
        if index >= self.*.len {
            return null;
        }
        return self.*.ptr + index;
    }
}
