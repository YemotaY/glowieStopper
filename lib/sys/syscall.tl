// =============================================================================
// glowieStopper Standard Library — Syscall Wrappers
// =============================================================================
// Thin wrappers around INT 0x80 / SYSCALL instruction. These are the
// userspace entry points into the kernel.
// =============================================================================

module lib.sys.syscall;

// Syscall numbers (must match kernel/syscall/dispatch.tl)
const SYS_EXIT:      u64 = 0;
const SYS_READ:      u64 = 1;
const SYS_WRITE:     u64 = 2;
const SYS_OPEN:      u64 = 3;
const SYS_CLOSE:     u64 = 4;
const SYS_SEEK:      u64 = 5;
const SYS_STAT:      u64 = 6;
const SYS_MKDIR:     u64 = 7;
const SYS_UNLINK:    u64 = 8;
const SYS_FORK:      u64 = 10;
const SYS_EXEC:      u64 = 11;
const SYS_WAIT:      u64 = 12;
const SYS_GETPID:    u64 = 13;
const SYS_YIELD:     u64 = 14;
const SYS_SLEEP:     u64 = 15;
const SYS_MMAP:      u64 = 20;
const SYS_MUNMAP:    u64 = 21;
const SYS_BRK:       u64 = 22;
const SYS_SEND:      u64 = 30;
const SYS_RECV:      u64 = 31;
const SYS_SHM_CREATE: u64 = 32;
const SYS_SHM_MAP:   u64 = 33;
const SYS_SHM_UNMAP: u64 = 34;
const SYS_TIME:      u64 = 40;
const SYS_DEBUG:     u64 = 255;

// =============================================================================
// Raw Syscall (x86_64: args in RDI, RSI, RDX, R10, R8, R9; num in RAX)
// =============================================================================
fn syscall0(num: u64) -> u64 {
    let ret: u64;
    asm volatile {
        "syscall"
        : "=a"(ret)
        : "a"(num)
        : "rcx", "r11", "memory"
    }
    return ret;
}

fn syscall1(num: u64, a1: u64) -> u64 {
    let ret: u64;
    asm volatile {
        "syscall"
        : "=a"(ret)
        : "a"(num), "D"(a1)
        : "rcx", "r11", "memory"
    }
    return ret;
}

fn syscall2(num: u64, a1: u64, a2: u64) -> u64 {
    let ret: u64;
    asm volatile {
        "syscall"
        : "=a"(ret)
        : "a"(num), "D"(a1), "S"(a2)
        : "rcx", "r11", "memory"
    }
    return ret;
}

fn syscall3(num: u64, a1: u64, a2: u64, a3: u64) -> u64 {
    let ret: u64;
    asm volatile {
        "syscall"
        : "=a"(ret)
        : "a"(num), "D"(a1), "S"(a2), "d"(a3)
        : "rcx", "r11", "memory"
    }
    return ret;
}

fn syscall4(num: u64, a1: u64, a2: u64, a3: u64, a4: u64) -> u64 {
    let ret: u64;
    asm volatile {
        "mov r10, %4"
        "syscall"
        : "=a"(ret)
        : "a"(num), "D"(a1), "S"(a2), "d"(a3), "r"(a4)
        : "rcx", "r10", "r11", "memory"
    }
    return ret;
}

// =============================================================================
// Process
// =============================================================================
pub fn exit(code: i32) -> void {
    syscall1(SYS_EXIT, cast(u64, code));
    // Never returns
}

pub fn fork() -> i32 {
    return cast(i32, syscall0(SYS_FORK));
}

pub fn exec(path: *u8, argv: **u8) -> i32 {
    return cast(i32, syscall2(SYS_EXEC, cast(u64, path), cast(u64, argv)));
}

pub fn wait(pid: u32) -> i32 {
    return cast(i32, syscall1(SYS_WAIT, cast(u64, pid)));
}

pub fn getpid() -> u32 {
    return cast(u32, syscall0(SYS_GETPID));
}

pub fn yield_cpu() -> void {
    syscall0(SYS_YIELD);
}

pub fn sleep(ms: u64) -> void {
    syscall1(SYS_SLEEP, ms);
}

// =============================================================================
// File System
// =============================================================================
pub fn read(fd: i32, buf: *mut u8, size: usize) -> i64 {
    return cast(i64, syscall3(SYS_READ, cast(u64, fd), cast(u64, buf), cast(u64, size)));
}

pub fn write(fd: i32, buf: *u8, size: usize) -> i64 {
    return cast(i64, syscall3(SYS_WRITE, cast(u64, fd), cast(u64, buf), cast(u64, size)));
}

pub fn open(path: *u8, flags: u32) -> i32 {
    return cast(i32, syscall2(SYS_OPEN, cast(u64, path), cast(u64, flags)));
}

pub fn close(fd: i32) -> i32 {
    return cast(i32, syscall1(SYS_CLOSE, cast(u64, fd)));
}

pub fn seek(fd: i32, offset: i64, whence: u32) -> i64 {
    return cast(i64, syscall3(SYS_SEEK, cast(u64, fd), cast(u64, offset), cast(u64, whence)));
}

pub fn stat(path: *u8, buf: *mut void) -> i32 {
    return cast(i32, syscall2(SYS_STAT, cast(u64, path), cast(u64, buf)));
}

pub fn mkdir(path: *u8, mode: u32) -> i32 {
    return cast(i32, syscall2(SYS_MKDIR, cast(u64, path), cast(u64, mode)));
}

pub fn unlink(path: *u8) -> i32 {
    return cast(i32, syscall1(SYS_UNLINK, cast(u64, path)));
}

// =============================================================================
// Memory
// =============================================================================
pub fn mmap(addr: u64, len: usize, prot: u32, flags: u32) -> *mut void {
    return cast(*mut void, syscall4(SYS_MMAP, addr, cast(u64, len),
                                     cast(u64, prot), cast(u64, flags)));
}

pub fn munmap(addr: *mut void, len: usize) -> i32 {
    return cast(i32, syscall2(SYS_MUNMAP, cast(u64, addr), cast(u64, len)));
}

pub fn brk(addr: *mut void) -> *mut void {
    return cast(*mut void, syscall1(SYS_BRK, cast(u64, addr)));
}

// Simple alloc/free using brk (userspace heap)
let mut heap_end: u64 = 0;

pub fn alloc(size: usize) -> *mut void {
    if heap_end == 0 {
        heap_end = cast(u64, brk(null));
    }
    let ptr: u64 = heap_end;
    heap_end = heap_end + cast(u64, size);
    brk(cast(*mut void, heap_end));
    return cast(*mut void, ptr);
}

pub fn free(ptr: *mut void) -> void {
    // Simple brk allocator doesn't support individual frees
    // A real malloc would use a free-list or buddy allocator
}

// =============================================================================
// IPC
// =============================================================================
pub fn send(pid: u32, type: u32, data: *u8, len: usize) -> i32 {
    return cast(i32, syscall4(SYS_SEND, cast(u64, pid), cast(u64, type),
                               cast(u64, data), cast(u64, len)));
}

pub fn recv(msg_buf: *mut void) -> i32 {
    return cast(i32, syscall1(SYS_RECV, cast(u64, msg_buf)));
}

// =============================================================================
// Time
// =============================================================================
pub fn time() -> u64 {
    return syscall0(SYS_TIME);
}

// =============================================================================
// Debug
// =============================================================================
pub fn debug(msg: *u8) -> void {
    syscall1(SYS_DEBUG, cast(u64, msg));
}
