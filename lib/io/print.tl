// =============================================================================
// glowieStopper Standard Library — Print / Format
// =============================================================================
// Formatted output to file descriptors via syscalls.
// Userspace printf-like facility.
// =============================================================================

module lib.io.print;

import lib.sys.syscall;
import lib.core.string;

// =============================================================================
// Low-Level Write
// =============================================================================
pub fn write_str(fd: i32, s: *u8) -> void {
    let n: usize = string.len(s);
    syscall.write(fd, s, n);
}

pub fn write_char(fd: i32, c: u8) -> void {
    let buf: [u8; 1] = [c];
    syscall.write(fd, &buf[0], 1);
}

pub fn write_line(fd: i32, s: *u8) -> void {
    write_str(fd, s);
    write_char(fd, '\n');
}

// =============================================================================
// Stdout / Stderr Convenience
// =============================================================================
pub fn print(s: *u8) -> void {
    write_str(1, s);
}

pub fn println(s: *u8) -> void {
    write_line(1, s);
}

pub fn eprint(s: *u8) -> void {
    write_str(2, s);
}

pub fn eprintln(s: *u8) -> void {
    write_line(2, s);
}

// =============================================================================
// Number Printing
// =============================================================================
pub fn print_u64(value: u64) -> void {
    let mut buf: [u8; 21];
    string.format_u64(value, &mut buf[0], 21);
    print(&buf[0]);
}

pub fn print_i64(value: i64) -> void {
    if value < 0 {
        print("-");
        print_u64(cast(u64, -value));
    } else {
        print_u64(cast(u64, value));
    }
}

pub fn print_hex(value: u64) -> void {
    let mut buf: [u8; 19];
    string.format_hex(value, &mut buf[0], 19);
    print(&buf[0]);
}

// =============================================================================
// Simple Format String
// =============================================================================
// Supports: %s (string), %d (signed decimal), %u (unsigned decimal),
//           %x (hex), %c (char), %% (literal %)
// =============================================================================
pub fn printf(fmt: *u8, args: ...) -> void {
    let mut i: usize = 0;
    let mut arg_idx: usize = 0;

    while (fmt + i).* != 0 {
        if (fmt + i).* == '%' {
            i = i + 1;
            if (fmt + i).* == 0 { break; }

            switch (fmt + i).* {
                case 's': {
                    let s: *u8 = va_arg(args, arg_idx, *u8);
                    arg_idx = arg_idx + 1;
                    if s != null { print(s); } else { print("(null)"); }
                }
                case 'd': {
                    let v: i64 = va_arg(args, arg_idx, i64);
                    arg_idx = arg_idx + 1;
                    print_i64(v);
                }
                case 'u': {
                    let v: u64 = va_arg(args, arg_idx, u64);
                    arg_idx = arg_idx + 1;
                    print_u64(v);
                }
                case 'x': {
                    let v: u64 = va_arg(args, arg_idx, u64);
                    arg_idx = arg_idx + 1;
                    print_hex(v);
                }
                case 'c': {
                    let c: u8 = va_arg(args, arg_idx, u8);
                    arg_idx = arg_idx + 1;
                    write_char(1, c);
                }
                case '%': {
                    write_char(1, '%');
                }
                default: {
                    write_char(1, '%');
                    write_char(1, (fmt + i).*);
                }
            }
        } else {
            write_char(1, (fmt + i).*);
        }
        i = i + 1;
    }
}
