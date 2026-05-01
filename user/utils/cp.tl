// =============================================================================
// glowieStopper Utilities — cp
// =============================================================================
// Copy files.
// Usage: cp <source> <destination>
// =============================================================================

module user.utils.cp;

import lib.io.print;
import lib.sys.syscall;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    if args.*.argc < 3 {
        print.eprintln("Usage: cp <source> <destination>");
        return 1;
    }

    let src_path: *u8 = process.get_arg(1);
    let dst_path: *u8 = process.get_arg(2);

    let src_fd: i64 = syscall.open(src_path, 0);  // O_RDONLY
    if src_fd < 0 {
        print.eprint("cp: cannot open '");
        print.eprint(src_path);
        print.eprintln("'");
        return 1;
    }

    let dst_fd: i64 = syscall.open(dst_path, 0x201);  // O_WRONLY | O_CREATE
    if dst_fd < 0 {
        print.eprint("cp: cannot create '");
        print.eprint(dst_path);
        print.eprintln("'");
        syscall.close(cast(u32, src_fd));
        return 1;
    }

    let mut buf: [u8; 4096];
    let mut total: u64 = 0;

    loop {
        let n: i64 = syscall.read(cast(u32, src_fd), &mut buf[0], 4096);
        if n <= 0 { break; }
        syscall.write(cast(u32, dst_fd), &buf[0], cast(usize, n));
        total = total + cast(u64, n);
    }

    syscall.close(cast(u32, src_fd));
    syscall.close(cast(u32, dst_fd));

    return 0;
}
