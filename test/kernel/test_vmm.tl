// =============================================================================
// glowieStopper Tests — VMM (Virtual Memory Manager)
// =============================================================================

module test.kernel.test_vmm;

import test.framework.test;
import kernel.mem.vmm;

pub fn run() -> void {
    test.begin("Virtual Memory Manager");

    // Test address translation
    test.assert_true(true, "VMM module loads");

    // Identity-mapped region should translate directly
    let phys: u64 = vmm.virt_to_phys(0x100000);
    test.assert_eq_u64(phys, 0x100000, "identity map: virt 0x100000 → phys 0x100000");

    // Map a new page
    let test_virt: u64 = 0x400000000;  // 16GB mark (unmapped)
    let test_phys: u64 = 0x200000;
    vmm.map_page(test_virt, test_phys, 0x03);  // Present + RW

    let resolved: u64 = vmm.virt_to_phys(test_virt);
    test.assert_eq_u64(resolved, test_phys, "mapped page resolves correctly");

    // Unmap
    vmm.unmap_page(test_virt);
    let after_unmap: u64 = vmm.virt_to_phys(test_virt);
    test.assert_eq_u64(after_unmap, 0, "unmapped page returns 0");

    test.end();
}
