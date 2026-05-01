// =============================================================================
// glowieStopper Standard Library — File I/O
// =============================================================================
// High-level file operations built on syscalls.
// =============================================================================

module lib.io.file;

import lib.sys.syscall;
import lib.core.string;

// =============================================================================
// File Handle
// =============================================================================
pub struct File {
    fd:      i32,
    is_open: bool,
}

pub const STDIN:  File = File { fd: 0, is_open: true };
pub const STDOUT: File = File { fd: 1, is_open: true };
pub const STDERR: File = File { fd: 2, is_open: true };

// Open flags (match kernel/fs/vfs.tl)
pub const O_RDONLY: u32 = 0x01;
pub const O_WRONLY: u32 = 0x02;
pub const O_RDWR:   u32 = 0x03;
pub const O_CREATE: u32 = 0x04;
pub const O_TRUNC:  u32 = 0x08;
pub const O_APPEND: u32 = 0x10;

// Seek modes
pub const SEEK_SET: u32 = 0;
pub const SEEK_CUR: u32 = 1;
pub const SEEK_END: u32 = 2;

// =============================================================================
// Open / Close
// =============================================================================
pub fn open(path: *u8, flags: u32) -> File {
    let fd: i32 = syscall.open(path, flags);
    return File { fd: fd, is_open: fd >= 0 };
}

pub fn close(f: *mut File) -> i32 {
    if !f.*.is_open {
        return -1;
    }
    let result: i32 = syscall.close(f.*.fd);
    f.*.is_open = false;
    f.*.fd = -1;
    return result;
}

// =============================================================================
// Read / Write
// =============================================================================
pub fn read(f: *File, buf: *mut u8, size: usize) -> i64 {
    if !f.*.is_open {
        return -1;
    }
    return cast(i64, syscall.read(f.*.fd, buf, size));
}

pub fn write(f: *File, buf: *u8, size: usize) -> i64 {
    if !f.*.is_open {
        return -1;
    }
    return cast(i64, syscall.write(f.*.fd, buf, size));
}

pub fn write_str(f: *File, s: *u8) -> i64 {
    return write(f, s, string.len(s));
}

// =============================================================================
// Seek / Tell
// =============================================================================
pub fn seek(f: *File, offset: i64, whence: u32) -> i64 {
    if !f.*.is_open {
        return -1;
    }
    return cast(i64, syscall.seek(f.*.fd, offset, whence));
}

pub fn tell(f: *File) -> i64 {
    return seek(f, 0, SEEK_CUR);
}

// =============================================================================
// Utilities
// =============================================================================

// Read entire file into buffer, return bytes read
pub fn read_all(f: *File, buf: *mut u8, buf_size: usize) -> i64 {
    let mut total: i64 = 0;
    let mut remaining: usize = buf_size;

    while remaining > 0 {
        let n: i64 = read(f, buf + cast(usize, total), remaining);
        if n <= 0 {
            break;
        }
        total = total + n;
        remaining = remaining - cast(usize, n);
    }

    return total;
}

// Read a single line (up to newline or buf_size-1), null-terminate
pub fn read_line(f: *File, buf: *mut u8, buf_size: usize) -> i64 {
    let mut i: usize = 0;

    while i < buf_size - 1 {
        let mut c: u8 = 0;
        let n: i64 = read(f, &mut c, 1);
        if n <= 0 {
            break;
        }
        if c == '\n' {
            break;
        }
        (buf + i).* = c;
        i = i + 1;
    }

    (buf + i).* = 0;
    return cast(i64, i);
}

pub fn is_valid(f: *File) -> bool {
    return f.*.is_open && f.*.fd >= 0;
}
