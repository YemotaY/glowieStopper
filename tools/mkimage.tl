// =============================================================================
// glowieStopper — Disk Image Builder (mkimage)
// =============================================================================
// Creates a bootable disk image from assembled bootloader stages,
// the kernel executable, and userspace binaries.
//
// Image Layout:
//   Sector 0:       Stage 1 (MBR, 512 bytes)
//   Sectors 1-16:   Stage 2 (8KB)
//   Sectors 17-48:  Stage 3 (16KB)
//   Sectors 49+:    Kernel (.texe)
//   After kernel:   tFS filesystem with /bin contents
//
// Usage: mkimage --stage1 s1.bin --stage2 s2.bin --stage3 s3.bin
//                --kernel kernel.texe --bin bindir/ -o glowieStopper.img
// =============================================================================

module tools.mkimage;

import lib.io.file;
import lib.io.print;
import lib.core.string;
import lib.core.mem;
import lib.sys.process;

const SECTOR_SIZE:    usize = 512;
const STAGE1_SECTOR:  usize = 0;
const STAGE2_SECTOR:  usize = 1;
const STAGE2_SECTORS: usize = 16;
const STAGE3_SECTOR:  usize = 17;
const STAGE3_SECTORS: usize = 32;
const KERNEL_SECTOR:  usize = 49;
const IMAGE_SIZE:     usize = 16777216;  // 16MB default

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    let mut stage1_path: *u8 = null;
    let mut stage2_path: *u8 = null;
    let mut stage3_path: *u8 = null;
    let mut kernel_path: *u8 = null;
    let mut bin_path:    *u8 = null;
    let mut output_path: *u8 = "glowieStopper.img";

    // Parse arguments
    let mut i: u32 = 1;
    while i < args.*.argc {
        let arg: *u8 = process.get_arg(i);

        if string.equal(arg, "--stage1") { i = i + 1; stage1_path = process.get_arg(i); }
        else if string.equal(arg, "--stage2") { i = i + 1; stage2_path = process.get_arg(i); }
        else if string.equal(arg, "--stage3") { i = i + 1; stage3_path = process.get_arg(i); }
        else if string.equal(arg, "--kernel") { i = i + 1; kernel_path = process.get_arg(i); }
        else if string.equal(arg, "--bin")    { i = i + 1; bin_path = process.get_arg(i); }
        else if string.equal(arg, "-o")       { i = i + 1; output_path = process.get_arg(i); }

        i = i + 1;
    }

    if stage1_path == null || kernel_path == null {
        print.eprintln("mkimage: --stage1 and --kernel are required");
        return 1;
    }

    // Create output image (zero-filled)
    let mut image: [u8; 16777216];
    mem.zero(&mut image[0], IMAGE_SIZE);

    // Write Stage 1 at sector 0
    if !write_at(&mut image[0], STAGE1_SECTOR * SECTOR_SIZE, stage1_path, SECTOR_SIZE) {
        return 1;
    }
    // Ensure boot signature
    image[510] = 0x55;
    image[511] = 0xAA;

    // Write Stage 2 at sectors 1-16
    if stage2_path != null {
        write_at(&mut image[0], STAGE2_SECTOR * SECTOR_SIZE, stage2_path,
                 STAGE2_SECTORS * SECTOR_SIZE);
    }

    // Write Stage 3 at sectors 17-48
    if stage3_path != null {
        write_at(&mut image[0], STAGE3_SECTOR * SECTOR_SIZE, stage3_path,
                 STAGE3_SECTORS * SECTOR_SIZE);
    }

    // Write kernel at sector 49
    let kernel_offset: usize = KERNEL_SECTOR * SECTOR_SIZE;
    let kernel_max: usize = IMAGE_SIZE - kernel_offset;
    write_at(&mut image[0], kernel_offset, kernel_path, kernel_max);

    // Write image to file
    let out: file.File = file.open(output_path, file.O_WRONLY | file.O_CREATE | file.O_TRUNC);
    if !file.is_valid(&out) {
        print.eprint("mkimage: cannot create ");
        print.eprintln(output_path);
        return 1;
    }

    file.write(&out, &image[0], IMAGE_SIZE);
    file.close(&mut out);

    print.print("mkimage: wrote ");
    print.print(output_path);
    print.print(" (");
    print.print_u64(cast(u64, IMAGE_SIZE));
    print.println(" bytes)");

    return 0;
}

fn write_at(image: *mut u8, offset: usize, path: *u8, max_size: usize) -> bool {
    let f: file.File = file.open(path, file.O_RDONLY);
    if !file.is_valid(&f) {
        print.eprint("mkimage: cannot open ");
        print.eprintln(path);
        return false;
    }

    let n: i64 = file.read(&f, image + offset, max_size);
    file.close(&mut f);

    if n <= 0 {
        print.eprint("mkimage: empty file ");
        print.eprintln(path);
        return false;
    }

    print.print("  ");
    print.print(path);
    print.print(" → offset 0x");
    print.print_hex(cast(u64, offset));
    print.print(" (");
    print.print_u64(cast(u64, n));
    print.println(" bytes)");

    return true;
}
