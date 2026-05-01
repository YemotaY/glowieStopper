// =============================================================================
// glowieStopper Kernel — Syscall Table
// =============================================================================
// Defines all system call numbers and their signatures for documentation
// and userspace library generation.
// =============================================================================

module kernel.syscall.table;

// =============================================================================
// Syscall Table
// =============================================================================
// This serves as the authoritative reference for all syscalls.
// Format: number, name, args, return, description
//
// | # | Name       | Args                          | Return | Description         |
// |---|------------|-------------------------------|--------|---------------------|
// | 0 | exit       | (code: i32)                   | -      | Terminate process   |
// | 1 | read       | (fd: i32, buf: *u8, n: usize) | i64    | Read from file      |
// | 2 | write      | (fd: i32, buf: *u8, n: usize) | i64    | Write to file       |
// | 3 | open       | (path: *u8, flags: u32)       | i32    | Open file           |
// | 4 | close      | (fd: i32)                     | i32    | Close file          |
// | 5 | seek       | (fd: i32, off: i64, w: u32)   | i64    | Seek in file        |
// | 6 | stat       | (path: *u8, buf: *StatBuf)    | i32    | Get file status     |
// | 7 | mkdir      | (path: *u8, mode: u32)        | i32    | Create directory     |
// | 8 | unlink     | (path: *u8)                   | i32    | Delete file         |
// |10 | fork       | ()                            | i32    | Fork process        |
// |11 | exec       | (path: *u8, argv: **u8)       | i32    | Execute program     |
// |12 | wait       | (pid: u32)                    | i32    | Wait for process    |
// |13 | getpid     | ()                            | u32    | Get process ID      |
// |14 | yield      | ()                            | void   | Yield CPU           |
// |15 | sleep      | (ms: u64)                     | void   | Sleep for ms        |
// |20 | mmap       | (addr, len, prot, flags, fd, off) | *void | Map memory     |
// |21 | munmap     | (addr: *void, len: usize)     | i32    | Unmap memory        |
// |22 | brk        | (addr: *void)                 | *void  | Adjust heap break   |
// |30 | send       | (pid, type, data, len)        | i32    | Send IPC message    |
// |31 | recv       | (msg_buf: *Message)           | i32    | Receive IPC message |
// |32 | shm_create | (name: *u8, size: usize)      | u32    | Create shared mem   |
// |33 | shm_map    | (id: u32, vaddr: u64)         | u64    | Map shared mem      |
// |34 | shm_unmap  | (id: u32, vaddr: u64)         | void   | Unmap shared mem    |
// |40 | time       | ()                            | u64    | Get uptime in ms    |
// |255| debug      | (msg: *u8)                    | void   | Debug print         |
// =============================================================================
