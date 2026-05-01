// =============================================================================
// glowieStopper Kernel — Process Management
// =============================================================================
// Process structure, creation, destruction, and state management.
// Each process has its own address space, kernel stack, and context.
// =============================================================================

module kernel.proc.process;

import kernel.mem.pmm;
import kernel.mem.vmm;
import kernel.mem.heap;
import kernel.drivers.serial;
import lib.core.mem;
import lib.core.string;

// =============================================================================
// Process States
// =============================================================================
pub const STATE_CREATED:   u32 = 0;
pub const STATE_READY:     u32 = 1;
pub const STATE_RUNNING:   u32 = 2;
pub const STATE_BLOCKED:   u32 = 3;
pub const STATE_SLEEPING:  u32 = 4;
pub const STATE_ZOMBIE:    u32 = 5;
pub const STATE_DEAD:      u32 = 6;

// =============================================================================
// CPU Context (saved/restored during context switch)
// =============================================================================
pub struct CPUContext {
    // Callee-saved registers (System V ABI)
    r15: u64,
    r14: u64,
    r13: u64,
    r12: u64,
    rbp: u64,
    rbx: u64,
    // Instruction pointer (return address on stack)
    rip: u64,
}

// =============================================================================
// Process Control Block (PCB)
// =============================================================================
pub struct Process {
    pid:            u32,
    parent_pid:     u32,
    state:          u32,
    priority:       u32,          // 0 = highest, 255 = lowest
    name:           [u8; 64],     // Process name

    // CPU context (saved during switch)
    context:        CPUContext,

    // Memory
    pml4_phys:      u64,          // Physical address of page table root
    kernel_stack:   u64,          // Kernel stack base (physical)
    kernel_stack_top: u64,        // Top of kernel stack (RSP0)
    user_stack:     u64,          // User stack base (virtual)

    // Scheduling
    time_slice:     u32,          // Remaining time slice (ms)
    total_time:     u64,          // Total CPU time used (ticks)
    sleep_until:    u64,          // Wake time for sleeping processes

    // File descriptors
    fd_table:       [i32; 16],    // Simple FD table (index → VFS handle)
    fd_count:       usize,

    // Process tree
    next:           *mut Process, // Next in scheduler queue
    children:       *mut Process, // First child
    sibling:        *mut Process, // Next sibling

    // Exit
    exit_code:      i32,
}

// =============================================================================
// Process Table
// =============================================================================
const MAX_PROCESSES: usize = 256;
let mut process_table: [*mut Process; 256];
let mut next_pid: u32 = 1;
let mut current_process: *mut Process = null;

const KERNEL_STACK_SIZE: usize = 16384;  // 16KB per process kernel stack
const USER_STACK_SIZE:   usize = 65536;  // 64KB per process user stack
const DEFAULT_TIME_SLICE: u32 = 10;      // 10ms time slice

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    for i in 0..MAX_PROCESSES {
        process_table[i] = null;
    }
    next_pid = 1;
}

// =============================================================================
// Process Creation
// =============================================================================

/// Create a new kernel process (runs in ring 0).
/// Returns PID or 0 on failure.
pub fn create(name: *u8, entry: fn() -> void) -> u32 {
    // Allocate PCB
    let proc: *mut Process = cast(*mut Process, heap.alloc(sizeof(Process)));
    if proc == null {
        serial.println("Process: Failed to allocate PCB");
        return 0;
    }
    mem.set(cast(*mut u8, proc), 0, sizeof(Process));

    // Assign PID
    let pid: u32 = next_pid;
    next_pid = next_pid + 1;

    if cast(usize, pid) >= MAX_PROCESSES {
        heap.free(cast(*mut void, proc));
        return 0;
    }

    proc.*.pid = pid;
    proc.*.parent_pid = 0;
    proc.*.state = STATE_CREATED;
    proc.*.priority = 128;  // Default priority (middle)
    proc.*.time_slice = DEFAULT_TIME_SLICE;
    proc.*.total_time = 0;

    // Copy name
    string.copy_n(&mut proc.*.name[0], name, 63);

    // Allocate kernel stack (4 pages = 16KB)
    let kstack_phys: u64 = pmm.alloc_pages(KERNEL_STACK_SIZE / pmm.PAGE_SIZE);
    if kstack_phys == 0 {
        heap.free(cast(*mut void, proc));
        return 0;
    }
    proc.*.kernel_stack = kstack_phys;
    proc.*.kernel_stack_top = kstack_phys + cast(u64, KERNEL_STACK_SIZE);

    // Create address space
    proc.*.pml4_phys = vmm.create_address_space();
    if proc.*.pml4_phys == 0 {
        pmm.free_pages(kstack_phys, KERNEL_STACK_SIZE / pmm.PAGE_SIZE);
        heap.free(cast(*mut void, proc));
        return 0;
    }

    // Set up initial context
    // When context_switch restores this context, it will "return" to the entry point
    let stack_top: u64 = proc.*.kernel_stack_top;
    proc.*.context.rip = cast(u64, entry as *void);
    proc.*.context.rbp = stack_top;
    proc.*.context.rbx = 0;
    proc.*.context.r12 = 0;
    proc.*.context.r13 = 0;
    proc.*.context.r14 = 0;
    proc.*.context.r15 = 0;

    // Initialize FD table (-1 = closed)
    for i in 0..16 {
        proc.*.fd_table[i] = -1;
    }

    // Register in process table
    process_table[cast(usize, pid)] = proc;
    proc.*.state = STATE_READY;

    serial.print("    Process created: PID=");
    serial.print_dec(cast(usize, pid));
    serial.print(" name=");
    serial.println(name);

    return pid;
}

// =============================================================================
// Process State Changes
// =============================================================================

pub fn get_current() -> *mut Process {
    return current_process;
}

pub fn set_current(proc: *mut Process) -> void {
    current_process = proc;
}

pub fn get_by_pid(pid: u32) -> *mut Process {
    if cast(usize, pid) >= MAX_PROCESSES {
        return null;
    }
    return process_table[cast(usize, pid)];
}

pub fn set_state(proc: *mut Process, new_state: u32) -> void {
    proc.*.state = new_state;
}

pub fn exit(code: i32) -> void {
    let proc: *mut Process = current_process;
    if proc == null {
        return;
    }

    proc.*.exit_code = code;
    proc.*.state = STATE_ZOMBIE;

    serial.print("    Process exited: PID=");
    serial.print_dec(cast(usize, proc.*.pid));
    serial.print(" code=");
    serial.print_dec(cast(usize, code));
    serial.println("");

    // Yield to scheduler
    import kernel.proc.scheduler;
    scheduler.yield_cpu();
}

pub fn destroy(proc: *mut Process) -> void {
    if proc == null {
        return;
    }

    let pid: u32 = proc.*.pid;

    // Free kernel stack
    if proc.*.kernel_stack != 0 {
        pmm.free_pages(proc.*.kernel_stack, KERNEL_STACK_SIZE / pmm.PAGE_SIZE);
    }

    // Free address space (pages)
    // TODO: Walk page tables and free all user pages

    // Remove from process table
    process_table[cast(usize, pid)] = null;

    // Free PCB
    heap.free(cast(*mut void, proc));
}

// =============================================================================
// Process Waiting
// =============================================================================

pub fn wait_any() -> i32 {
    // Wait for any child to become zombie
    let proc: *mut Process = current_process;
    if proc == null {
        return -1;
    }

    // For now, just sleep
    proc.*.state = STATE_BLOCKED;
    import kernel.proc.scheduler;
    scheduler.yield_cpu();

    return 0;
}

pub fn wait_pid(pid: u32) -> i32 {
    let target: *mut Process = get_by_pid(pid);
    if target == null {
        return -1;
    }

    while target.*.state != STATE_ZOMBIE {
        current_process.*.state = STATE_BLOCKED;
        import kernel.proc.scheduler;
        scheduler.yield_cpu();
    }

    let code: i32 = target.*.exit_code;
    destroy(target);
    return code;
}
