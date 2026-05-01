// =============================================================================
// glowieStopper Standard Library — String Operations
// =============================================================================
// Null-terminated string utilities. No heap allocation — all operations work
// on caller-provided buffers or return pointers into existing strings.
// =============================================================================

module lib.core.string;

import lib.core.mem;

// =============================================================================
// Length
// =============================================================================
pub fn len(s: *u8) -> usize {
    let mut i: usize = 0;
    while (s + i).* != 0 {
        i = i + 1;
    }
    return i;
}

// =============================================================================
// Comparison
// =============================================================================
pub fn equal(a: *u8, b: *u8) -> bool {
    let mut i: usize = 0;
    while (a + i).* != 0 && (b + i).* != 0 {
        if (a + i).* != (b + i).* {
            return false;
        }
        i = i + 1;
    }
    return (a + i).* == (b + i).*;  // Both must be NUL
}

pub fn compare(a: *u8, b: *u8) -> i32 {
    let mut i: usize = 0;
    while (a + i).* != 0 && (b + i).* != 0 {
        if (a + i).* < (b + i).* { return -1; }
        if (a + i).* > (b + i).* { return 1; }
        i = i + 1;
    }
    if (a + i).* == 0 && (b + i).* != 0 { return -1; }
    if (a + i).* != 0 && (b + i).* == 0 { return 1; }
    return 0;
}

pub fn compare_n(a: *u8, b: *u8, n: usize) -> i32 {
    for i in 0..n {
        if (a + i).* == 0 && (b + i).* == 0 { return 0; }
        if (a + i).* < (b + i).* { return -1; }
        if (a + i).* > (b + i).* { return 1; }
    }
    return 0;
}

// =============================================================================
// Copy
// =============================================================================
pub fn copy(dst: *mut u8, src: *u8) -> void {
    let mut i: usize = 0;
    while (src + i).* != 0 {
        (dst + i).* = (src + i).*;
        i = i + 1;
    }
    (dst + i).* = 0;
}

pub fn copy_n(dst: *mut u8, src: *u8, max_len: usize) -> void {
    let mut i: usize = 0;
    while i < max_len && (src + i).* != 0 {
        (dst + i).* = (src + i).*;
        i = i + 1;
    }
    if i < max_len + 1 {
        (dst + i).* = 0;
    }
}

// =============================================================================
// Concatenation (into buffer)
// =============================================================================
pub fn concat(dst: *mut u8, dst_size: usize, a: *u8, b: *u8) -> void {
    let a_len: usize = len(a);
    let b_len: usize = len(b);
    let total: usize = a_len + b_len;

    let copy_a: usize = if a_len >= dst_size - 1 { dst_size - 1 } else { a_len };
    mem.copy(dst, a, copy_a);

    let remaining: usize = dst_size - 1 - copy_a;
    let copy_b: usize = if b_len >= remaining { remaining } else { b_len };
    mem.copy(dst + copy_a, b, copy_b);

    (dst + copy_a + copy_b).* = 0;
}

pub fn append(dst: *mut u8, dst_size: usize, src: *u8) -> void {
    let dst_len: usize = len(dst);
    if dst_len >= dst_size - 1 {
        return;
    }
    let remaining: usize = dst_size - 1 - dst_len;
    copy_n(dst + dst_len, src, remaining);
}

// =============================================================================
// Search
// =============================================================================
pub fn find_char(s: *u8, c: u8) -> isize {
    let mut i: usize = 0;
    while (s + i).* != 0 {
        if (s + i).* == c {
            return cast(isize, i);
        }
        i = i + 1;
    }
    return -1;
}

pub fn find_last_char(s: *u8, c: u8) -> isize {
    let slen: usize = len(s);
    let mut i: usize = slen;
    while i > 0 {
        i = i - 1;
        if (s + i).* == c {
            return cast(isize, i);
        }
    }
    return -1;
}

pub fn contains(haystack: *u8, needle: *u8) -> bool {
    return find(haystack, needle) >= 0;
}

pub fn find(haystack: *u8, needle: *u8) -> isize {
    let h_len: usize = len(haystack);
    let n_len: usize = len(needle);

    if n_len == 0 { return 0; }
    if n_len > h_len { return -1; }

    for i in 0..(h_len - n_len + 1) {
        if compare_n(haystack + i, needle, n_len) == 0 {
            return cast(isize, i);
        }
    }
    return -1;
}

// =============================================================================
// Predicates
// =============================================================================
pub fn starts_with(s: *u8, prefix: *u8) -> bool {
    let p_len: usize = len(prefix);
    if p_len > len(s) { return false; }
    return compare_n(s, prefix, p_len) == 0;
}

pub fn ends_with(s: *u8, suffix: *u8) -> bool {
    let s_len: usize = len(s);
    let x_len: usize = len(suffix);
    if x_len > s_len { return false; }
    return compare_n(s + (s_len - x_len), suffix, x_len) == 0;
}

pub fn is_empty(s: *u8) -> bool {
    return (s + 0).* == 0;
}

// =============================================================================
// Character Classification
// =============================================================================
pub fn is_digit(c: u8) -> bool {
    return c >= '0' && c <= '9';
}

pub fn is_alpha(c: u8) -> bool {
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

pub fn is_alnum(c: u8) -> bool {
    return is_alpha(c) || is_digit(c);
}

pub fn is_space(c: u8) -> bool {
    return c == ' ' || c == '\t' || c == '\n' || c == '\r';
}

pub fn is_upper(c: u8) -> bool {
    return c >= 'A' && c <= 'Z';
}

pub fn is_lower(c: u8) -> bool {
    return c >= 'a' && c <= 'z';
}

pub fn to_upper(c: u8) -> u8 {
    if is_lower(c) { return c - 32; }
    return c;
}

pub fn to_lower(c: u8) -> u8 {
    if is_upper(c) { return c + 32; }
    return c;
}

// =============================================================================
// Number Conversion
// =============================================================================
pub fn parse_u64(s: *u8) -> u64 {
    let mut result: u64 = 0;
    let mut i: usize = 0;

    // Skip leading whitespace
    while (s + i).* != 0 && is_space((s + i).*) {
        i = i + 1;
    }

    // Check hex prefix
    if (s + i).* == '0' && ((s + i + 1).* == 'x' || (s + i + 1).* == 'X') {
        i = i + 2;
        while (s + i).* != 0 {
            let c: u8 = (s + i).*;
            if is_digit(c) {
                result = result * 16 + cast(u64, c - '0');
            } else if c >= 'a' && c <= 'f' {
                result = result * 16 + cast(u64, c - 'a' + 10);
            } else if c >= 'A' && c <= 'F' {
                result = result * 16 + cast(u64, c - 'A' + 10);
            } else {
                break;
            }
            i = i + 1;
        }
    } else {
        // Decimal
        while (s + i).* != 0 && is_digit((s + i).*) {
            result = result * 10 + cast(u64, (s + i).* - '0');
            i = i + 1;
        }
    }

    return result;
}

pub fn parse_i64(s: *u8) -> i64 {
    let mut i: usize = 0;
    let mut negative: bool = false;

    while (s + i).* != 0 && is_space((s + i).*) {
        i = i + 1;
    }

    if (s + i).* == '-' {
        negative = true;
        i = i + 1;
    } else if (s + i).* == '+' {
        i = i + 1;
    }

    let val: u64 = parse_u64(s + i);
    if negative {
        return -cast(i64, val);
    }
    return cast(i64, val);
}

pub fn format_u64(value: u64, buf: *mut u8, buf_size: usize) -> usize {
    if buf_size == 0 { return 0; }

    if value == 0 {
        (buf + 0).* = '0';
        (buf + 1).* = 0;
        return 1;
    }

    let mut tmp: [u8; 20];
    let mut i: usize = 0;
    let mut v: u64 = value;

    while v > 0 {
        tmp[i] = cast(u8, (v % 10)) + '0';
        v = v / 10;
        i = i + 1;
    }

    let out_len: usize = if i >= buf_size { buf_size - 1 } else { i };
    for j in 0..out_len {
        (buf + j).* = tmp[i - 1 - j];
    }
    (buf + out_len).* = 0;
    return out_len;
}

pub fn format_hex(value: u64, buf: *mut u8, buf_size: usize) -> usize {
    if buf_size < 3 { return 0; }

    let hex: *u8 = "0123456789abcdef";
    (buf + 0).* = '0';
    (buf + 1).* = 'x';

    if value == 0 {
        (buf + 2).* = '0';
        (buf + 3).* = 0;
        return 3;
    }

    let mut tmp: [u8; 16];
    let mut i: usize = 0;
    let mut v: u64 = value;

    while v > 0 {
        tmp[i] = (hex + cast(usize, v & 0x0F)).*;
        v = v >> 4;
        i = i + 1;
    }

    let max_digits: usize = buf_size - 3;  // "0x" + NUL
    let out_len: usize = if i > max_digits { max_digits } else { i };
    for j in 0..out_len {
        (buf + 2 + j).* = tmp[i - 1 - j];
    }
    (buf + 2 + out_len).* = 0;
    return 2 + out_len;
}

// =============================================================================
// Tokenizer (split by delimiter)
// =============================================================================
pub fn split_next(s: *mut *u8, delim: u8) -> *u8 {
    let start: *u8 = s.*.*;
    if (start + 0).* == 0 {
        return null;
    }

    let mut i: usize = 0;
    while (start + i).* != 0 && (start + i).* != delim {
        i = i + 1;
    }

    if (start + i).* == delim {
        // Cast to *mut and zero-terminate this token in-place
        let mutable: *mut u8 = cast(*mut u8, start);
        (mutable + i).* = 0;
        s.*.* = cast(*u8, start + i + 1);
    } else {
        s.*.* = cast(*u8, start + i);  // End of string
    }

    return start;
}
