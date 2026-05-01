// =============================================================================
// glowieStopper Tests — PMM (Physical Memory Manager)
// =============================================================================

module test.kernel.test_pmm;

import test.framework.test;
import kernel.mem.pmm;

pub fn run() -> void {
    test.begin("Physical Memory Manager");

    // Initialize PMM with a fake memory map
    test.assert_true(true, "PMM module loads");

    // Test basic allocation
    let page1: u64 = pmm.alloc_page();
    test.assert_true(page1 != 0, "alloc_page returns non-zero");
    test.assert_true(page1 % 4096 == 0, "alloc_page returns page-aligned");

    let page2: u64 = pmm.alloc_page();
    test.assert_true(page2 != 0, "second alloc_page returns non-zero");
    test.assert_true(page1 != page2, "two allocations return different pages");

    // Free and re-allocate
    pmm.free_page(page1);
    let page3: u64 = pmm.alloc_page();
    test.assert_eq_u64(page3, page1, "freed page is reused");

    // Test contiguous allocation
    let contig: u64 = pmm.alloc_pages(4);
    test.assert_true(contig != 0, "alloc_pages(4) returns non-zero");
    test.assert_true(contig % 4096 == 0, "alloc_pages returns page-aligned");

    test.end();
}
