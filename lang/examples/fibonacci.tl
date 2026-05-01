// =============================================================================
// glowieStopper Example: Fibonacci
// =============================================================================
// Computes and prints Fibonacci numbers iteratively and recursively.
//
// Build:  tlc fibonacci.tl -o fibonacci.tobj
//         tlink fibonacci.tobj lib/*.tobj -o fibonacci
// =============================================================================

module examples.fibonacci;

import lib.io.print;

// Iterative Fibonacci - O(n) time, O(1) space
fn fib_iter(n: u64) -> u64 {
    if n <= 1 { return n; }

    let mut a: u64 = 0;
    let mut b: u64 = 1;
    let mut i: u64 = 2;

    while i <= n {
        let tmp: u64 = a + b;
        a = b;
        b = tmp;
        i = i + 1;
    }

    return b;
}

// Recursive Fibonacci - O(2^n) time (for demonstration only)
fn fib_rec(n: u64) -> u64 {
    if n <= 1 { return n; }
    return fib_rec(n - 1) + fib_rec(n - 2);
}

pub fn main() -> i32 {
    print.println("Fibonacci Sequence (iterative):");
    print.println("-------------------------------");

    let mut i: u64 = 0;
    while i <= 30 {
        print.print("fib(");
        print.print_u64(i);
        print.print(") = ");
        print.print_u64(fib_iter(i));
        print.println("");
        i = i + 1;
    }

    print.println("");
    print.println("Fibonacci (recursive, first 15):");
    print.println("--------------------------------");

    i = 0;
    while i <= 15 {
        print.print("fib(");
        print.print_u64(i);
        print.print(") = ");
        print.print_u64(fib_rec(i));
        print.println("");
        i = i + 1;
    }

    return 0;
}
