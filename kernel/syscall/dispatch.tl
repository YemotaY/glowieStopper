// =============================================================================
// glowieStopper Kernel — System Call Dispatch
// =============================================================================
// Maps syscall numbers to handler functions.
// Syscalls are invoked via INT 0x80 or SYSCALL instruction.
// =============================================================================

module kernel.syscall.dispatch;

import kernel.fs.vfs;
import kernel.proc.process;
import kernel.proc.scheduler;
import kernel.ipc.message;
import kernel.ipc.shm;
import kernel.mem.heap;
import kernel.mem.pmm;
import kernel.drivers.serial;

// =============================================================================
// Syscall Numbers
// =============================================================================
pub const SYS_EXIT:      u64 = 0;
pub const SYS_READ:      u64 = 1;
pub const SYS_WRITE:     u64 = 2;
pub const SYS_OPEN:      u64 = 3;
pub const SYS_CLOSE:     u64 = 4;
pub const SYS_SEEK:      u64 = 5;
pub const SYS_STAT:      u64 = 6;
pub const SYS_MKDIR:     u64 = 7;
pub const SYS_UNLINK:    u64 = 8;
pub const SYS_FORK:      u64 = 10;
pub const SYS_EXEC:      u64 = 11;
pub const SYS_WAIT:      u64 = 12;
pub const SYS_GETPID:    u64 = 13;
pub const SYS_YIELD:     u64 = 14;
pub const SYS_SLEEP:     u64 = 15;
pub const SYS_MMAP:      u64 = 20;
pub const SYS_MUNMAP:    u64 = 21;
pub const SYS_BRK:       u64 = 22;
pub const SYS_SEND:      u64 = 30;
pub const SYS_RECV:      u64 = 31;
pub const SYS_SHM_CREATE: u64 = 32;
pub const SYS_SHM_MAP:   u64 = 33;
pub const SYS_SHM_UNMAP: u64 = 34;
pub const SYS_TIME:      u64 = 40;
pub const SYS_DEBUG:     u64 = 255;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Initialize IPC subsystems
    message.init();
    shm.init();
    serial.println("    Syscall dispatch initialized.");
}

// =============================================================================
// Syscall Dispatcher
// =============================================================================
// Called from interrupt handler with:
//   syscall_num in RAX
//   args in RDI, RSI, RDX, R10, R8, R9
// Returns result in RAX
// =============================================================================
pub fn handle(num: u64, arg1: u64, arg2: u64, arg3: u64,
              arg4: u64, arg5: u64, arg6: u64) -> u64 {

    switch num {
        case SYS_EXIT: {
            process.exit(cast(i32, arg1));
            return 0;
        }

        case SYS_READ: {
            // read(fd, buffer, size)
            let result: i64 = vfs.read(cast(i32, arg1), cast(*mut u8, arg2), cast(usize, arg3));
            return cast(u64, result);
        }

        case SYS_WRITE: {
            // write(fd, buffer, size)
            let result: i64 = vfs.write(cast(i32, arg1), cast(*u8, arg2), cast(usize, arg3));
            return cast(u64, result);
        }

        case SYS_OPEN: {
            // open(path, flags)
            let result: i32 = vfs.open(cast(*u8, arg1), cast(u32, arg2));
            return cast(u64, result);
        }

        case SYS_CLOSE: {
            // close(fd)
            let result: i32 = vfs.close(cast(i32, arg1));
            return cast(u64, result);
        }

        case SYS_SEEK: {
            // seek(fd, offset, whence)
            let result: i64 = vfs.seek(cast(i32, arg1), cast(i64, arg2), cast(u32, arg3));
            return cast(u64, result);
        }

        case SYS_STAT: {
            // stat(path, buf)
            let result: i32 = vfs.stat(cast(*u8, arg1), cast(*mut vfs.FileStat, arg2));
            return cast(u64, result);
        }

        case SYS_GETPID: {
            let current: *mut process.Process = process.get_current();
            if current != null {
                return cast(u64, current.*.pid);
            }
            return 0;
        }

        case SYS_YIELD: {
            scheduler.yield_cpu();
            return 0;
        }

        case SYS_SLEEP: {
            // sleep(ms)
            scheduler.sleep(arg1);
            return 0;
        }

        case SYS_WAIT: {
            // wait(pid)
            let result: i32 = process.wait_pid(cast(u32, arg1));
            return cast(u64, result);
        }

        case SYS_SEND: {
            // send(target_pid, type, data, length)
            let result: i32 = message.send(
                cast(u32, arg1), cast(u32, arg2),
                cast(*u8, arg3), cast(usize, arg4)
            );
            return cast(u64, result);
        }

        case SYS_RECV: {
            // recv(msg_buf)
            let result: i32 = message.receive(cast(*mut message.Message, arg1));
            return cast(u64, result);
        }

        case SYS_SHM_CREATE: {
            // shm_create(name, size)
            let result: u32 = shm.create(cast(*u8, arg1), cast(usize, arg2));
            return cast(u64, result);
        }

        case SYS_SHM_MAP: {
            // shm_map(id, vaddr)
            let result: u64 = shm.map(cast(u32, arg1), arg2);
            return result;
        }

        case SYS_SHM_UNMAP: {
            // shm_unmap(id, vaddr)
            shm.unmap(cast(u32, arg1), arg2);
            return 0;
        }

        case SYS_TIME: {
            import kernel.drivers.pit;
            return pit.get_uptime_ms();
        }

        case SYS_DEBUG: {
            // debug(string)
            serial.println(cast(*u8, arg1));
            return 0;
        }

        default: {
            serial.print("Unknown syscall: ");
            serial.print_hex(num);
            serial.println("");
            return cast(u64, -1);
        }
    }
}
