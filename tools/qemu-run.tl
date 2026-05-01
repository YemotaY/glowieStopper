// =============================================================================
// glowieStopper — QEMU Launch Tool
// =============================================================================
// Written in tLang. Executes QEMU to test the glowieStopper disk image.
//
// NOTE: QEMU is a TESTING tool only — it is NOT required to build glowieStopper.
// glowieStopper builds itself with its own toolchain (tasm, tlc, tlink, tbuild).
// QEMU is only used to run the image on a development host for convenience
// instead of flashing to real hardware.
//
// Usage: qemu-run [image]
//        Default image: build/glowieStopper.img
// =============================================================================

module tools.qemu_run;

import lib.io.print;
import lib.io.file;
import lib.core.string;
import lib.sys.syscall;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    let mut image: *u8 = "build/glowieStopper.img";
    if args.*.argc >= 2 {
        image = process.get_arg(1);
    }

    // Verify image exists
    let probe: file.File = file.open(image, file.O_RDONLY);
    if !file.is_valid(&probe) {
        print.eprint("Error: Image not found: ");
        print.eprintln(image);
        print.eprintln("Run 'tbuild image' first.");
        return 1;
    }
    file.close(&mut probe);

    print.println("=== Starting glowieStopper in QEMU ===");
    print.print("Image: ");
    print.println(image);
    print.println("Press Ctrl+A, X to exit QEMU");
    print.println("");

    // Build QEMU argument list
    let mut argv: [*u8; 16];
    let mut argc: u32 = 0;

    argv[argc] = "qemu-system-x86_64";                    argc = argc + 1;
    argv[argc] = "-drive";                                  argc = argc + 1;

    // Build drive option: "file=<image>,format=raw,if=ide"
    let mut drive_opt: [u8; 256];
    string.copy(&mut drive_opt[0], "file=");
    string.append(&mut drive_opt[0], 256, image);
    string.append(&mut drive_opt[0], 256, ",format=raw,if=ide");
    argv[argc] = &drive_opt[0];                             argc = argc + 1;

    argv[argc] = "-m";                                      argc = argc + 1;
    argv[argc] = "256M";                                    argc = argc + 1;
    argv[argc] = "-serial";                                 argc = argc + 1;
    argv[argc] = "stdio";                                   argc = argc + 1;
    argv[argc] = "-no-reboot";                              argc = argc + 1;
    argv[argc] = "-no-shutdown";                            argc = argc + 1;
    argv[argc] = "-vga";                                    argc = argc + 1;
    argv[argc] = "std";                                     argc = argc + 1;

    // exec replaces this process with QEMU
    syscall.exec("qemu-system-x86_64", &argv[0]);

    // If exec returns, QEMU was not found
    print.eprintln("Error: qemu-system-x86_64 not found.");
    print.eprintln("QEMU is only needed for testing — not for building glowieStopper.");
    print.eprintln("You can also flash build/glowieStopper.img to real hardware.");
    return 1;
}
