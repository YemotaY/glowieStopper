// =============================================================================
// glowieStopper Utilities — cat
// =============================================================================
// Concatenate and print files.
// =============================================================================

module user.utils.cat;

import lib.io.print;
import lib.sys.syscall;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    if args.*.argc < 2 {
        // Read from stdin
        let mut buf: [u8; 4096];
        loop {
            let n: i64 = syscall.read(0, &mut buf[0], 4096);
            if n <= 0 { break; }
            syscall.write(1, &buf[0], cast(usize, n));
        }
        return 0;
    }

    let mut exit_code: i32 = 0;
    let mut i: u32 = 1;
    while i < args.*.argc {
        let path: *u8 = process.get_arg(i);
        let fd: i64 = syscall.open(path, 0);
        if fd < 0 {
            print.eprint("cat: ");
            print.eprint(path);
            print.eprintln(": No such file or directory");
            exit_code = 1;
        } else {
            let mut buf: [u8; 4096];
            loop {
                let n: i64 = syscall.read(cast(u32, fd), &mut buf[0], 4096);
                if n <= 0 { break; }
                syscall.write(1, &buf[0], cast(usize, n));
            }
            syscall.close(cast(u32, fd));
        }
        i = i + 1;
    }

    return exit_code;
}
