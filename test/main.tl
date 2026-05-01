// =============================================================================
// glowieStopper Test Runner
// =============================================================================
// Runs all test suites and reports overall results.
// =============================================================================

module test.main;

import lib.io.print;
import test.framework.test;
import test.kernel.test_pmm;
import test.kernel.test_vmm;
import test.kernel.test_scheduler;
import test.lang.test_compiler;
import test.integration.test_full;

pub fn main() -> i32 {
    print.println("########################################");
    print.println("#       glowieStopper Test Runner            #");
    print.println("########################################");
    print.println("");

    let mut total_failures: u32 = 0;

    // Kernel tests
    test_pmm.run();
    total_failures = total_failures + test.get_failures();

    test_vmm.run();
    total_failures = total_failures + test.get_failures();

    test_scheduler.run();
    total_failures = total_failures + test.get_failures();

    // Compiler tests
    test_compiler.run();
    total_failures = total_failures + test.get_failures();

    // Integration tests (stdlib)
    test_full.run();
    total_failures = total_failures + test.get_failures();

    // Final report
    print.println("");
    print.println("########################################");
    if total_failures == 0 {
        print.println("#   ALL TEST SUITES PASSED             #");
    } else {
        print.print("#   TOTAL FAILURES: ");
        print.print_u64(cast(u64, total_failures));
        print.println("");
    }
    print.println("########################################");

    if total_failures > 0 {
        return 1;
    }
    return 0;
}
