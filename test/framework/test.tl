// =============================================================================
// glowieStopper Test Framework
// =============================================================================
// Minimal test runner written in tLang. No external dependencies.
//
// Usage:
//   test.begin("Test Suite Name");
//   test.assert_eq_u64(actual, expected, "description");
//   test.assert_true(condition, "description");
//   test.end();
// =============================================================================

module test.framework.test;

import lib.io.print;

let mut total_tests:  u32 = 0;
let mut passed_tests: u32 = 0;
let mut failed_tests: u32 = 0;
let mut suite_name:   [u8; 64];

pub fn begin(name: *u8) -> void {
    total_tests = 0;
    passed_tests = 0;
    failed_tests = 0;
    lib.core.string.copy_n(&mut suite_name[0], name, 63);

    print.println("========================================");
    print.print("  Test Suite: ");
    print.println(name);
    print.println("========================================");
}

pub fn end() -> void {
    print.println("----------------------------------------");
    print.print("  Total:  "); print.print_u64(cast(u64, total_tests)); print.println("");
    print.print("  Passed: "); print.print_u64(cast(u64, passed_tests)); print.println("");
    print.print("  Failed: "); print.print_u64(cast(u64, failed_tests)); print.println("");
    print.println("========================================");

    if failed_tests == 0 {
        print.println("  ALL TESTS PASSED");
    } else {
        print.println("  SOME TESTS FAILED");
    }
    print.println("");
}

fn pass(desc: *u8) -> void {
    total_tests = total_tests + 1;
    passed_tests = passed_tests + 1;
    print.print("  [PASS] ");
    print.println(desc);
}

fn fail(desc: *u8) -> void {
    total_tests = total_tests + 1;
    failed_tests = failed_tests + 1;
    print.print("  [FAIL] ");
    print.println(desc);
}

// =============================================================================
// Assertions
// =============================================================================
pub fn assert_true(condition: bool, desc: *u8) -> void {
    if condition { pass(desc); } else { fail(desc); }
}

pub fn assert_false(condition: bool, desc: *u8) -> void {
    if !condition { pass(desc); } else { fail(desc); }
}

pub fn assert_eq_u64(actual: u64, expected: u64, desc: *u8) -> void {
    if actual == expected {
        pass(desc);
    } else {
        fail(desc);
        print.print("    Expected: "); print.print_u64(expected); print.println("");
        print.print("    Actual:   "); print.print_u64(actual);   print.println("");
    }
}

pub fn assert_eq_i64(actual: i64, expected: i64, desc: *u8) -> void {
    if actual == expected {
        pass(desc);
    } else {
        fail(desc);
        print.print("    Expected: "); print.print_i64(expected); print.println("");
        print.print("    Actual:   "); print.print_i64(actual);   print.println("");
    }
}

pub fn assert_eq_u8(actual: u8, expected: u8, desc: *u8) -> void {
    assert_eq_u64(cast(u64, actual), cast(u64, expected), desc);
}

pub fn assert_eq_bool(actual: bool, expected: bool, desc: *u8) -> void {
    if actual == expected { pass(desc); } else { fail(desc); }
}

pub fn assert_eq_str(actual: *u8, expected: *u8, desc: *u8) -> void {
    if lib.core.string.equal(actual, expected) {
        pass(desc);
    } else {
        fail(desc);
        print.print("    Expected: \""); print.print(expected); print.println("\"");
        print.print("    Actual:   \""); print.print(actual);   print.println("\"");
    }
}

pub fn assert_not_null(ptr: *u8, desc: *u8) -> void {
    if ptr != null { pass(desc); } else { fail(desc); }
}

pub fn assert_null(ptr: *u8, desc: *u8) -> void {
    if ptr == null { pass(desc); } else { fail(desc); }
}

pub fn get_failures() -> u32 {
    return failed_tests;
}

import lib.core.string;
