// =============================================================================
// glowieStopper Standard Library — Process Utilities
// =============================================================================
// High-level process management built on syscalls.
// =============================================================================

module lib.sys.process;

import lib.sys.syscall;
import lib.io.print;
import lib.core.string;

// =============================================================================
// Process Info
// =============================================================================
pub fn getpid() -> u32 {
    return syscall.getpid();
}

pub fn exit(code: i32) -> void {
    syscall.exit(code);
}

pub fn yield_cpu() -> void {
    syscall.yield_cpu();
}

pub fn sleep_ms(ms: u64) -> void {
    syscall.sleep(ms);
}

// =============================================================================
// Fork + Exec
// =============================================================================
pub fn fork() -> i32 {
    return syscall.fork();
}

// Spawn a new process: fork + exec
pub fn spawn(path: *u8, argv: **u8) -> i32 {
    let pid: i32 = syscall.fork();
    if pid == 0 {
        // Child
        syscall.exec(path, argv);
        // If exec returns, it failed
        syscall.exit(1);
    }
    return pid;  // Parent gets child PID, or -1 on error
}

// Wait for child process to exit
pub fn wait(pid: u32) -> i32 {
    return syscall.wait(pid);
}

// Spawn and wait
pub fn run(path: *u8, argv: **u8) -> i32 {
    let pid: i32 = spawn(path, argv);
    if pid < 0 {
        return -1;
    }
    return wait(cast(u32, pid));
}

// =============================================================================
// Environment / Arguments (simplified)
// =============================================================================
// In glowieStopper, program arguments are passed via a structure at a known
// address in the process address space, set up by exec().

pub struct ProgramArgs {
    argc: u32,
    argv: **u8,
}

const PROGRAM_ARGS_ADDR: u64 = 0x600000;  // Convention

pub fn get_args() -> *ProgramArgs {
    return cast(*ProgramArgs, PROGRAM_ARGS_ADDR);
}

pub fn get_argc() -> u32 {
    return get_args().*.argc;
}

pub fn get_argv() -> **u8 {
    return get_args().*.argv;
}

pub fn get_arg(index: u32) -> *u8 {
    let args: *ProgramArgs = get_args();
    if index >= args.*.argc {
        return null;
    }
    return (args.*.argv + cast(usize, index)).*;
}
