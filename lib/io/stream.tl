// =============================================================================
// glowieStopper Standard Library — Buffered Stream I/O
// =============================================================================
// Wraps raw file descriptors with buffered read/write for performance.
// =============================================================================

module lib.io.stream;

import lib.io.file;
import lib.sys.syscall;
import lib.core.mem;

// =============================================================================
// Stream
// =============================================================================
const STREAM_BUF_SIZE: usize = 4096;

pub struct Stream {
    file:       file.File,
    rbuf:       [u8; 4096],     // Read buffer
    rpos:       usize,          // Current read position
    rlen:       usize,          // Bytes available in read buffer
    wbuf:       [u8; 4096],     // Write buffer
    wpos:       usize,          // Current write position
}

pub fn wrap(f: file.File) -> Stream {
    let mut s: Stream;
    s.file = f;
    s.rpos = 0;
    s.rlen = 0;
    s.wpos = 0;
    return s;
}

pub fn open(path: *u8, flags: u32) -> Stream {
    let f: file.File = file.open(path, flags);
    return wrap(f);
}

pub fn close(s: *mut Stream) -> void {
    flush(s);
    file.close(&mut s.*.file);
}

// =============================================================================
// Buffered Read
// =============================================================================
pub fn read_byte(s: *mut Stream) -> i32 {
    if s.*.rpos >= s.*.rlen {
        // Refill buffer
        let n: i64 = file.read(&s.*.file, &mut s.*.rbuf[0], STREAM_BUF_SIZE);
        if n <= 0 {
            return -1;  // EOF or error
        }
        s.*.rpos = 0;
        s.*.rlen = cast(usize, n);
    }

    let c: u8 = s.*.rbuf[s.*.rpos];
    s.*.rpos = s.*.rpos + 1;
    return cast(i32, c);
}

pub fn read(s: *mut Stream, buf: *mut u8, size: usize) -> i64 {
    let mut total: usize = 0;

    while total < size {
        let c: i32 = read_byte(s);
        if c < 0 {
            break;
        }
        (buf + total).* = cast(u8, c);
        total = total + 1;
    }

    return cast(i64, total);
}

pub fn read_line(s: *mut Stream, buf: *mut u8, buf_size: usize) -> i64 {
    let mut i: usize = 0;

    while i < buf_size - 1 {
        let c: i32 = read_byte(s);
        if c < 0 || c == cast(i32, '\n') {
            break;
        }
        (buf + i).* = cast(u8, c);
        i = i + 1;
    }

    (buf + i).* = 0;
    return cast(i64, i);
}

// =============================================================================
// Buffered Write
// =============================================================================
pub fn write_byte(s: *mut Stream, c: u8) -> void {
    s.*.wbuf[s.*.wpos] = c;
    s.*.wpos = s.*.wpos + 1;

    if s.*.wpos >= STREAM_BUF_SIZE {
        flush(s);
    }
}

pub fn write(s: *mut Stream, buf: *u8, size: usize) -> void {
    for i in 0..size {
        write_byte(s, (buf + i).*);
    }
}

pub fn write_str(s: *mut Stream, str: *u8) -> void {
    let mut i: usize = 0;
    while (str + i).* != 0 {
        write_byte(s, (str + i).*);
        i = i + 1;
    }
}

pub fn flush(s: *mut Stream) -> void {
    if s.*.wpos > 0 {
        file.write(&s.*.file, &s.*.wbuf[0], s.*.wpos);
        s.*.wpos = 0;
    }
}

pub fn is_valid(s: *Stream) -> bool {
    return file.is_valid(&s.*.file);
}
