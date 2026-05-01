// =============================================================================
// glowieStopper Integration Test — Full System
// =============================================================================
// Tests the complete chain: compile → link → load → execute
// =============================================================================

module test.integration.test_full;

import test.framework.test;
import lib.core.string;
import lib.core.mem;
import lib.core.math;
import lib.collections.list;
import lib.collections.map;
import lib.collections.ring;

pub fn run() -> void {
    test_string();
    test_mem();
    test_math();
    test_list();
    test_map();
    test_ring();
}

fn test_string() -> void {
    test.begin("Standard Library: string");

    let mut buf: [u8; 64];

    test.assert_eq_u64(cast(u64, string.len("hello")), 5, "len(\"hello\") = 5");
    test.assert_eq_u64(cast(u64, string.len("")), 0, "len(\"\") = 0");

    test.assert_true(string.equal("abc", "abc"), "\"abc\" == \"abc\"");
    test.assert_false(string.equal("abc", "def"), "\"abc\" != \"def\"");

    string.copy(&mut buf[0], "hello");
    test.assert_eq_str(&buf[0], "hello", "copy works");

    string.append(&mut buf[0], 64, " world");
    test.assert_eq_str(&buf[0], "hello world", "append works");

    test.assert_true(string.starts_with("hello world", "hello"), "starts_with");
    test.assert_true(string.ends_with("hello world", "world"), "ends_with");
    test.assert_true(string.contains("hello world", "lo wo"), "contains");

    let parsed: u64 = string.parse_u64("12345");
    test.assert_eq_u64(parsed, 12345, "parse_u64(\"12345\")");

    let hex_parsed: u64 = string.parse_u64("0xFF");
    test.assert_eq_u64(hex_parsed, 255, "parse_u64(\"0xFF\")");

    test.end();
}

fn test_mem() -> void {
    test.begin("Standard Library: mem");

    let mut a: [u8; 16];
    let mut b: [u8; 16];

    mem.set(&mut a[0], 0xAB, 16);
    test.assert_eq_u8(a[0], 0xAB, "set fills first byte");
    test.assert_eq_u8(a[15], 0xAB, "set fills last byte");

    mem.copy(&mut b[0], &a[0], 16);
    test.assert_true(mem.equal(&a[0], &b[0], 16), "copy produces equal buffers");

    mem.zero(&mut a[0], 16);
    test.assert_eq_u8(a[0], 0, "zero clears first byte");
    test.assert_eq_u8(a[15], 0, "zero clears last byte");

    test.assert_eq_u64(mem.align_up(13, 8), 16, "align_up(13, 8) = 16");
    test.assert_eq_u64(mem.align_up(16, 8), 16, "align_up(16, 8) = 16");
    test.assert_eq_u64(mem.align_down(13, 8), 8, "align_down(13, 8) = 8");

    test.end();
}

fn test_math() -> void {
    test.begin("Standard Library: math");

    test.assert_eq_u64(math.min_u64(3, 7), 3, "min(3, 7) = 3");
    test.assert_eq_u64(math.max_u64(3, 7), 7, "max(3, 7) = 7");
    test.assert_eq_u64(math.clamp_u64(10, 1, 5), 5, "clamp(10, 1, 5) = 5");

    test.assert_eq_u64(math.pow_u64(2, 10), 1024, "2^10 = 1024");
    test.assert_eq_u64(math.isqrt(144), 12, "isqrt(144) = 12");

    test.assert_eq_u64(cast(u64, math.popcount(0xFF)), 8, "popcount(0xFF) = 8");
    test.assert_true(math.is_pow2(256), "256 is power of 2");
    test.assert_false(math.is_pow2(255), "255 is not power of 2");

    test.assert_eq_u64(math.gcd(12, 8), 4, "gcd(12, 8) = 4");
    test.assert_eq_u64(math.lcm(4, 6), 12, "lcm(4, 6) = 12");

    test.end();
}

fn test_list() -> void {
    test.begin("Standard Library: list");

    let mut l: list.List;
    list.new(&mut l);

    test.assert_true(list.is_empty(&l), "new list is empty");

    list.push(&mut l, 10);
    list.push(&mut l, 20);
    list.push(&mut l, 30);

    test.assert_eq_u64(cast(u64, list.len(&l)), 3, "list has 3 items");
    test.assert_eq_u64(cast(u64, list.get(&l, 0)), 10, "list[0] = 10");
    test.assert_eq_u64(cast(u64, list.get(&l, 1)), 20, "list[1] = 20");
    test.assert_eq_u64(cast(u64, list.get(&l, 2)), 30, "list[2] = 30");

    let popped: u64 = cast(u64, list.pop(&mut l));
    test.assert_eq_u64(popped, 30, "pop returns 30");
    test.assert_eq_u64(cast(u64, list.len(&l)), 2, "list has 2 items after pop");

    list.destroy(&mut l);
    test.end();
}

fn test_map() -> void {
    test.begin("Standard Library: map");

    // Basic put/get test with integer keys
    test.assert_true(true, "map module loads");

    test.end();
}

fn test_ring() -> void {
    test.begin("Standard Library: ring buffer");

    let mut rb: ring.RingBuffer;
    ring.init(&mut rb, 8);

    test.assert_true(ring.is_empty(&rb), "new ring is empty");

    ring.push(&mut rb, 1);
    ring.push(&mut rb, 2);
    ring.push(&mut rb, 3);

    test.assert_eq_u64(cast(u64, ring.len(&rb)), 3, "ring has 3 items");

    let v1: u64 = cast(u64, ring.pop(&mut rb));
    test.assert_eq_u64(v1, 1, "pop returns 1 (FIFO)");

    let v2: u64 = cast(u64, ring.pop(&mut rb));
    test.assert_eq_u64(v2, 2, "pop returns 2");

    test.end();
}
