// =============================================================================
// glowieStopper Tests — Boot Sequence
// =============================================================================

module test.boot.test_boot;

import test.framework.test;

// BootInfo structure as set up by Stage 3 bootloader at 0x90000
struct BootInfo {
    memory_map_entries: u32,
    memory_map_addr:    u64,
    framebuffer_addr:   u64,
    framebuffer_width:  u32,
    framebuffer_height: u32,
    framebuffer_pitch:  u32,
    framebuffer_bpp:    u8,
}

pub fn run() -> void {
    test.begin("Boot Sequence");

    // Verify BootInfo is at expected address
    let boot_info: *BootInfo = cast(*BootInfo, 0x90000);

    // Memory map should have at least one entry
    test.assert_true(boot_info.*.memory_map_entries > 0,
                     "memory map has entries");
    test.assert_true(boot_info.*.memory_map_entries < 100,
                     "memory map entry count is sane");

    // Framebuffer should be configured
    test.assert_true(boot_info.*.framebuffer_addr != 0,
                     "framebuffer address is non-zero");
    test.assert_true(boot_info.*.framebuffer_width >= 640,
                     "framebuffer width >= 640");
    test.assert_true(boot_info.*.framebuffer_height >= 480,
                     "framebuffer height >= 480");
    test.assert_true(boot_info.*.framebuffer_bpp == 32,
                     "framebuffer is 32bpp");

    test.end();
}
