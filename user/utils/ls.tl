// =============================================================================
// glowieStopper Utilities — ls
// =============================================================================
// List directory contents.
// =============================================================================

module user.utils.ls;

import lib.io.print;
import lib.sys.syscall;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();
    let path: *u8 = if args.*.argc > 1 { process.get_arg(1) } else { "/" };

    let fd: i64 = syscall.open(path, 0);
    if fd < 0 {
        print.eprint("ls: cannot access '");
        print.eprint(path);
        print.eprintln("': No such file or directory");
        return 1;
    }

    let mut buf: [u8; 4096];
    let n: i64 = syscall.read(cast(u32, fd), &mut buf[0], 4096);
    if n > 0 {
        syscall.write(1, &buf[0], cast(usize, n));
    }

    syscall.close(cast(u32, fd));
    return 0;
}
