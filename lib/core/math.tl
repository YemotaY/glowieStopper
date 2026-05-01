// =============================================================================
// glowieStopper Standard Library — Math
// =============================================================================
// Integer math and bit manipulation. No floating-point (no FPU/SSE in kernel).
// Userspace may add soft-float later.
// =============================================================================

module lib.core.math;

// =============================================================================
// Basic Arithmetic
// =============================================================================
pub fn abs_i32(x: i32) -> i32 {
    if x < 0 { return -x; }
    return x;
}

pub fn abs_i64(x: i64) -> i64 {
    if x < 0 { return -x; }
    return x;
}

pub fn min_u32(a: u32, b: u32) -> u32 {
    if a < b { return a; }
    return b;
}

pub fn max_u32(a: u32, b: u32) -> u32 {
    if a > b { return a; }
    return b;
}

pub fn min_u64(a: u64, b: u64) -> u64 {
    if a < b { return a; }
    return b;
}

pub fn max_u64(a: u64, b: u64) -> u64 {
    if a > b { return a; }
    return b;
}

pub fn min_i32(a: i32, b: i32) -> i32 {
    if a < b { return a; }
    return b;
}

pub fn max_i32(a: i32, b: i32) -> i32 {
    if a > b { return a; }
    return b;
}

pub fn clamp_u32(val: u32, lo: u32, hi: u32) -> u32 {
    if val < lo { return lo; }
    if val > hi { return hi; }
    return val;
}

pub fn clamp_i32(val: i32, lo: i32, hi: i32) -> i32 {
    if val < lo { return lo; }
    if val > hi { return hi; }
    return val;
}

// =============================================================================
// Division with Rounding
// =============================================================================
pub fn div_ceil(a: u64, b: u64) -> u64 {
    return (a + b - 1) / b;
}

pub fn div_round(a: u64, b: u64) -> u64 {
    return (a + b / 2) / b;
}

// =============================================================================
// Power
// =============================================================================
pub fn pow_u64(base: u64, exp: u64) -> u64 {
    let mut result: u64 = 1;
    let mut b: u64 = base;
    let mut e: u64 = exp;

    while e > 0 {
        if (e & 1) != 0 {
            result = result * b;
        }
        b = b * b;
        e = e >> 1;
    }

    return result;
}

// Integer square root (floor)
pub fn isqrt(n: u64) -> u64 {
    if n == 0 { return 0; }

    let mut x: u64 = n;
    let mut y: u64 = (x + 1) / 2;

    while y < x {
        x = y;
        y = (x + n / x) / 2;
    }

    return x;
}

// =============================================================================
// Bit Manipulation
// =============================================================================
pub fn popcount(x: u64) -> u32 {
    let mut v: u64 = x;
    let mut count: u32 = 0;
    while v != 0 {
        count = count + 1;
        v = v & (v - 1);  // Clear lowest set bit
    }
    return count;
}

// Count leading zeros
pub fn clz(x: u64) -> u32 {
    if x == 0 { return 64; }
    let mut n: u32 = 0;
    let mut v: u64 = x;

    if (v & 0xFFFFFFFF00000000) == 0 { n = n + 32; v = v << 32; }
    if (v & 0xFFFF000000000000) == 0 { n = n + 16; v = v << 16; }
    if (v & 0xFF00000000000000) == 0 { n = n + 8;  v = v << 8;  }
    if (v & 0xF000000000000000) == 0 { n = n + 4;  v = v << 4;  }
    if (v & 0xC000000000000000) == 0 { n = n + 2;  v = v << 2;  }
    if (v & 0x8000000000000000) == 0 { n = n + 1;  }

    return n;
}

// Count trailing zeros
pub fn ctz(x: u64) -> u32 {
    if x == 0 { return 64; }
    let mut n: u32 = 0;
    let mut v: u64 = x;

    if (v & 0x00000000FFFFFFFF) == 0 { n = n + 32; v = v >> 32; }
    if (v & 0x000000000000FFFF) == 0 { n = n + 16; v = v >> 16; }
    if (v & 0x00000000000000FF) == 0 { n = n + 8;  v = v >> 8;  }
    if (v & 0x000000000000000F) == 0 { n = n + 4;  v = v >> 4;  }
    if (v & 0x0000000000000003) == 0 { n = n + 2;  v = v >> 2;  }
    if (v & 0x0000000000000001) == 0 { n = n + 1;  }

    return n;
}

// Log base 2 (floor)
pub fn log2(x: u64) -> u32 {
    if x == 0 { return 0; }
    return 63 - clz(x);
}

// Next power of two >= x
pub fn next_pow2(x: u64) -> u64 {
    if x == 0 { return 1; }
    if (x & (x - 1)) == 0 { return x; }  // Already a power of 2
    return cast(u64, 1) << (log2(x) + 1);
}

pub fn is_pow2(x: u64) -> bool {
    return x != 0 && (x & (x - 1)) == 0;
}

// Rotate left
pub fn rotl(x: u64, n: u32) -> u64 {
    let s: u32 = n & 63;
    return (x << s) | (x >> (64 - s));
}

// Rotate right
pub fn rotr(x: u64, n: u32) -> u64 {
    let s: u32 = n & 63;
    return (x >> s) | (x << (64 - s));
}

// Byte swap (endian conversion)
pub fn bswap16(x: u16) -> u16 {
    return (x >> 8) | (x << 8);
}

pub fn bswap32(x: u32) -> u32 {
    return ((x >> 24) & 0xFF)       |
           ((x >>  8) & 0xFF00)     |
           ((x <<  8) & 0xFF0000)   |
           ((x << 24) & 0xFF000000);
}

pub fn bswap64(x: u64) -> u64 {
    let lo: u64 = cast(u64, bswap32(cast(u32, x & 0xFFFFFFFF)));
    let hi: u64 = cast(u64, bswap32(cast(u32, x >> 32)));
    return (lo << 32) | hi;
}

// =============================================================================
// GCD / LCM
// =============================================================================
pub fn gcd(a: u64, b: u64) -> u64 {
    let mut x: u64 = a;
    let mut y: u64 = b;
    while y != 0 {
        let t: u64 = y;
        y = x % y;
        x = t;
    }
    return x;
}

pub fn lcm(a: u64, b: u64) -> u64 {
    if a == 0 || b == 0 { return 0; }
    return (a / gcd(a, b)) * b;
}

// =============================================================================
// Simple hash (FNV-1a)
// =============================================================================
pub fn hash_bytes(data: *u8, n: usize) -> u64 {
    let mut hash: u64 = 0xCBF29CE484222325;  // FNV offset basis
    for i in 0..n {
        hash = hash ^ cast(u64, (data + i).*);
        hash = hash * 0x100000001B3;           // FNV prime
    }
    return hash;
}

pub fn hash_str(s: *u8) -> u64 {
    let mut hash: u64 = 0xCBF29CE484222325;
    let mut i: usize = 0;
    while (s + i).* != 0 {
        hash = hash ^ cast(u64, (s + i).*);
        hash = hash * 0x100000001B3;
        i = i + 1;
    }
    return hash;
}
