// =============================================================================
// glowieStopper Kernel — Entry Point
// =============================================================================
// This is the first tLang code executed after the bootloader hands off
// control. The kernel entry point receives a pointer to the boot info
// structure and initializes all kernel subsystems.
// =============================================================================

module kernel.main;

import kernel.cpu.gdt;
import kernel.cpu.idt;
import kernel.mem.pmm;
import kernel.mem.vmm;
import kernel.mem.heap;
import kernel.proc.scheduler;
import kernel.proc.process;
import kernel.drivers.serial;
import kernel.drivers.vga;
import kernel.drivers.keyboard;
import kernel.drivers.mouse;
import kernel.drivers.pit;
import kernel.drivers.pic;
import kernel.fs.vfs;
import kernel.fs.tfs;
import kernel.syscall.dispatch;
import kernel.hal.hal;
import kernel.pci.pci;
import kernel.net.net;
import kernel.security.ring3;

// =============================================================================
// Boot Info Structure (passed by bootloader at 0x90000)
// =============================================================================
struct BootInfo {
    memory_map:     *MemoryMapEntry,  // +0x00
    memory_entries: u64,              // +0x08
    framebuffer:    u64,              // +0x10: physical address
    screen_width:   u64,              // +0x18
    screen_height:  u64,              // +0x20
    bpp:            u64,              // +0x28: bits per pixel
    pitch:          u64,              // +0x30: bytes per scanline
}

struct MemoryMapEntry {
    base:   u64,
    length: u64,
    type:   u32,
    acpi:   u32,
}

const MEMORY_AVAILABLE: u32 = 1;
const MEMORY_RESERVED:  u32 = 2;
const MEMORY_ACPI:      u32 = 3;

// =============================================================================
// Kernel Version
// =============================================================================
const VERSION_MAJOR: u32 = 0;
const VERSION_MINOR: u32 = 1;
const VERSION_PATCH: u32 = 0;
const VERSION_STRING: *u8 = "glowieStopper v0.1.0";

// =============================================================================
// Kernel Entry Point
// =============================================================================
// Called from Stage 3 bootloader with RDI = pointer to BootInfo
// =============================================================================
pub fn kernel_main(boot_info: *BootInfo) -> void {
    // Phase 1: Early initialization (no memory allocator yet)
    serial.init();
    serial.println(VERSION_STRING);
    serial.println("Kernel starting...");

    // Initialize CPU tables
    serial.println("  Setting up GDT...");
    gdt.init();

    serial.println("  Setting up IDT...");
    idt.init();

    // Initialize PIC (Programmable Interrupt Controller)
    serial.println("  Initializing PIC...");
    pic.init();

    // Phase 2: Memory initialization
    serial.println("  Initializing physical memory manager...");
    pmm.init(boot_info.*.memory_map, boot_info.*.memory_entries);

    serial.println("  Initializing virtual memory manager...");
    vmm.init();

    serial.println("  Initializing kernel heap...");
    heap.init();

    // Phase 3: Hardware initialization
    serial.println("  Initializing HAL...");
    hal.init(boot_info);

    serial.println("  Initializing timer (PIT)...");
    pit.init(1000);  // 1000 Hz = 1ms tick

    serial.println("  Initializing keyboard...");
    keyboard.init();

    serial.println("  Initializing mouse...");
    mouse.init();

    // Phase 4: Kernel services
    serial.println("  Initializing VFS...");
    vfs.init();

    serial.println("  Mounting tFS...");
    tfs.init();
    vfs.mount("/", tfs.get_fs());

    serial.println("  Initializing syscall interface...");
    dispatch.init();

    // Phase 4b: Security boundary (ring-3 + SMEP/SMAP + SYSCALL/SYSRET MSRs).
    ring3.init();

    // Phase 4c: PCI bus scan and network stack bring-up.
    pci.init();
    net.init();

    // Phase 5: Process management
    serial.println("  Initializing scheduler...");
    scheduler.init();

    // Phase 6: Create init process
    serial.println("  Starting init process...");
    let init_pid: u32 = process.create("init", init_process);
    if init_pid == 0 {
        panic("Failed to create init process");
    }

    serial.println("=======================================");
    serial.println(" glowieStopper booted successfully!");
    serial.println("=======================================");

    // Enable interrupts and start scheduling
    asm { "sti" : : : }
    scheduler.start();

    // Should never reach here
    panic("Scheduler returned to kernel_main");
}

// =============================================================================
// Init Process
// =============================================================================
// The first userspace process. Responsible for starting system services.
// =============================================================================
fn init_process() -> void {
    serial.println("[init] Starting system services...");

    // Initialize framebuffer console / GUI
    // This will be expanded as we build the GUI system

    // Start the shell
    let shell_pid: u32 = process.create("tsh", shell_entry);
    if shell_pid == 0 {
        serial.println("[init] ERROR: Failed to start shell");
        return;
    }

    serial.println("[init] Shell started.");

    // Init process becomes a zombie reaper
    while true {
        process.wait_any();
    }
}

fn shell_entry() -> void {
    // Placeholder for shell — will be replaced by actual tsh binary
    serial.println("[tsh] glowieStopper Shell v0.1");
    serial.println("[tsh] Type 'help' for commands.");

    while true {
        serial.print("t> ");
        // Read line, parse, execute — implemented in user/tsh/
        asm { "hlt" : : : }
    }
}

// =============================================================================
// Kernel Panic
// =============================================================================
pub fn panic(message: *u8) -> void {
    asm { "cli" : : : }
    serial.print("KERNEL PANIC: ");
    serial.println(message);

    // Dump registers for debugging
    serial.println("System halted.");

    // Halt forever
    while true {
        asm { "hlt" : : : }
    }
}
