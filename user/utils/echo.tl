// =============================================================================
// glowieStopper Utilities — echo
// =============================================================================
// Print arguments to stdout.
// =============================================================================

module user.utils.echo;

import lib.io.print;
import lib.sys.syscall;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    let mut i: u32 = 1;
    while i < args.*.argc {
        if i > 1 { print.write_char(' '); }
        print.write_str(process.get_arg(i));
        i = i + 1;
    }
    print.write_char('\n');

    return 0;
}
