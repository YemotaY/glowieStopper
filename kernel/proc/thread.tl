// =============================================================================
// glowieStopper Kernel — Thread Support
// =============================================================================
// Lightweight threads within a process (share address space).
// =============================================================================

module kernel.proc.thread;

import kernel.proc.process;
import kernel.proc.scheduler;
import kernel.mem.pmm;
import kernel.mem.heap;
import lib.core.mem;

// =============================================================================
// Thread Structure
// =============================================================================
pub struct Thread {
    tid:           u32,
    pid:           u32,         // Owning process
    state:         u32,
    context:       process.CPUContext,
    stack_base:    u64,         // Stack allocation base
    stack_size:    usize,
    next:          *mut Thread, // Next thread in process's thread list
}

const THREAD_STACK_SIZE: usize = 8192;  // 8KB per thread stack
let mut next_tid: u32 = 1;

// =============================================================================
// Thread Creation
// =============================================================================

pub fn create(proc: *mut process.Process, entry: fn() -> void) -> *mut Thread {
    let thread: *mut Thread = cast(*mut Thread, heap.alloc(sizeof(Thread)));
    if thread == null {
        return null;
    }
    mem.set(cast(*mut u8, thread), 0, sizeof(Thread));

    thread.*.tid = next_tid;
    next_tid = next_tid + 1;
    thread.*.pid = proc.*.pid;
    thread.*.state = process.STATE_READY;

    // Allocate stack
    let stack_pages: usize = THREAD_STACK_SIZE / pmm.PAGE_SIZE;
    let stack_phys: u64 = pmm.alloc_pages(stack_pages);
    if stack_phys == 0 {
        heap.free(cast(*mut void, thread));
        return null;
    }

    thread.*.stack_base = stack_phys;
    thread.*.stack_size = THREAD_STACK_SIZE;

    // Set up context
    let stack_top: u64 = stack_phys + cast(u64, THREAD_STACK_SIZE);
    thread.*.context.rip = cast(u64, entry as *void);
    thread.*.context.rbp = stack_top;
    thread.*.context.rbx = 0;
    thread.*.context.r12 = 0;
    thread.*.context.r13 = 0;
    thread.*.context.r14 = 0;
    thread.*.context.r15 = 0;

    return thread;
}

pub fn destroy(thread: *mut Thread) -> void {
    if thread == null {
        return;
    }

    if thread.*.stack_base != 0 {
        let pages: usize = thread.*.stack_size / pmm.PAGE_SIZE;
        pmm.free_pages(thread.*.stack_base, pages);
    }

    heap.free(cast(*mut void, thread));
}
