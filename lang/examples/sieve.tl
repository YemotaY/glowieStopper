// =============================================================================
// glowieStopper Example: Sieve of Eratosthenes
// =============================================================================
// Finds all prime numbers up to a limit using the classic sieve algorithm.
// =============================================================================

module examples.sieve;

import lib.io.print;
import lib.core.mem;

const MAX: usize = 10000;

pub fn main() -> i32 {
    let mut is_prime: [bool; 10000];
    mem.set(cast(*u8, &mut is_prime[0]), 1, MAX);

    is_prime[0] = false;
    is_prime[1] = false;

    let mut i: usize = 2;
    while i * i < MAX {
        if is_prime[i] {
            let mut j: usize = i * i;
            while j < MAX {
                is_prime[j] = false;
                j = j + i;
            }
        }
        i = i + 1;
    }

    print.println("Primes up to 10000:");
    let mut count: u32 = 0;
    i = 2;
    while i < MAX {
        if is_prime[i] {
            print.print_u64(cast(u64, i));
            print.print(" ");
            count = count + 1;
        }
        i = i + 1;
    }
    print.println("");
    print.print("Total primes found: ");
    print.print_u64(cast(u64, count));
    print.println("");

    return 0;
}
