// =============================================================================
// glowieStopper Kernel — Preemptive Scheduler
// =============================================================================
// Multi-level feedback queue scheduler with round-robin within each level.
//
// Priority levels: 0 (highest) to 3 (lowest)
//   Level 0: Real-time / interrupt handlers (time slice: 5ms)
//   Level 1: Interactive processes (time slice: 10ms)
//   Level 2: Normal processes (time slice: 20ms)
//   Level 3: Background / idle (time slice: 50ms)
//
// Processes that exhaust their time slice get demoted (up to level 3).
// Processes that voluntarily yield or block get promoted.
// =============================================================================

module kernel.proc.scheduler;

import kernel.proc.process;
import kernel.cpu.gdt;
import kernel.drivers.serial;

// =============================================================================
// Scheduler Configuration
// =============================================================================
const NUM_PRIORITY_LEVELS: usize = 4;
const TIME_SLICES: [u32; 4] = [5, 10, 20, 50];

// =============================================================================
// Run Queues
// =============================================================================
struct RunQueue {
    head: *mut process.Process,
    tail: *mut process.Process,
    count: usize,
}

let mut queues: [RunQueue; 4];
let mut idle_process: *mut process.Process = null;
let mut scheduler_running: bool = false;
let mut ticks: u64 = 0;

// Context switch function (assembly)
extern fn context_switch(old_ctx: *mut process.CPUContext, new_ctx: *process.CPUContext) -> void;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    for i in 0..NUM_PRIORITY_LEVELS {
        queues[i].head  = null;
        queues[i].tail  = null;
        queues[i].count = 0;
    }

    // Create idle process (runs when nothing else can)
    let idle_pid: u32 = process.create("idle", idle_loop);
    idle_process = process.get_by_pid(idle_pid);
    if idle_process != null {
        idle_process.*.priority = 255;  // Lowest possible
    }

    serial.println("    Scheduler initialized (4-level MLFQ).");
}

// =============================================================================
// Scheduler Entry Point
// =============================================================================

/// Start the scheduler (called once from kernel_main, never returns)
pub fn start() -> void {
    scheduler_running = true;

    // Pick first process to run
    let first: *mut process.Process = pick_next();
    if first == null {
        import kernel.main;
        main.panic("Scheduler: No processes to run");
    }

    first.*.state = process.STATE_RUNNING;
    process.set_current(first);

    // Set kernel stack for interrupts
    gdt.set_kernel_stack(first.*.kernel_stack_top);

    // Jump to the process (first context switch)
    // We create a dummy "old" context since there's nothing to save
    let mut dummy_ctx: process.CPUContext;
    context_switch(&mut dummy_ctx, &first.*.context);

    // Never reaches here
}

// =============================================================================
// Timer Tick (called from PIT IRQ handler)
// =============================================================================
pub fn tick() -> void {
    ticks = ticks + 1;

    if !scheduler_running {
        return;
    }

    let current: *mut process.Process = process.get_current();
    if current == null {
        return;
    }

    current.*.total_time = current.*.total_time + 1;

    // Wake sleeping processes
    wake_sleepers();

    // Decrement time slice
    if current.*.time_slice > 0 {
        current.*.time_slice = current.*.time_slice - 1;
    }

    // Time slice expired → preempt
    if current.*.time_slice == 0 {
        // Demote priority (MLFQ rule)
        let level: usize = priority_to_level(current.*.priority);
        if level < NUM_PRIORITY_LEVELS - 1 {
            current.*.priority = level_to_priority(level + 1);
        }

        schedule();
    }
}

// =============================================================================
// Scheduling Decision
// =============================================================================

/// Voluntary yield — process gives up CPU without penalty
pub fn yield_cpu() -> void {
    let current: *mut process.Process = process.get_current();
    if current == null {
        return;
    }

    // Promote priority for voluntary yield (reward cooperative behavior)
    let level: usize = priority_to_level(current.*.priority);
    if level > 0 {
        current.*.priority = level_to_priority(level - 1);
    }

    schedule();
}

/// Main scheduling function — picks next process and switches to it
fn schedule() -> void {
    let current: *mut process.Process = process.get_current();

    // Put current process back in queue (if still runnable)
    if current != null && current.*.state == process.STATE_RUNNING {
        current.*.state = process.STATE_READY;
        enqueue(current);
    }

    // Pick next process
    let next: *mut process.Process = pick_next();
    if next == null {
        // Nothing to run — use idle process
        next = idle_process;
    }

    if next == current {
        // Same process, just reset time slice
        let level: usize = priority_to_level(next.*.priority);
        next.*.time_slice = TIME_SLICES[level];
        next.*.state = process.STATE_RUNNING;
        return;
    }

    // Context switch
    next.*.state = process.STATE_RUNNING;
    let level: usize = priority_to_level(next.*.priority);
    next.*.time_slice = TIME_SLICES[level];

    // Update kernel stack pointer (for interrupts in ring 3 → ring 0)
    gdt.set_kernel_stack(next.*.kernel_stack_top);

    // Switch address space if different
    if current != null && current.*.pml4_phys != next.*.pml4_phys {
        import kernel.mem.vmm;
        vmm.switch_address_space(next.*.pml4_phys);
    }

    // Perform context switch
    let old: *mut process.Process = current;
    process.set_current(next);

    if old != null {
        context_switch(&mut old.*.context, &next.*.context);
    } else {
        let mut dummy: process.CPUContext;
        context_switch(&mut dummy, &next.*.context);
    }
}

// =============================================================================
// Queue Operations
// =============================================================================

/// Add a process to the appropriate run queue based on priority
pub fn enqueue(proc: *mut process.Process) -> void {
    let level: usize = priority_to_level(proc.*.priority);

    proc.*.next = null;

    if queues[level].tail == null {
        queues[level].head = proc;
        queues[level].tail = proc;
    } else {
        queues[level].tail.*.next = proc;
        queues[level].tail = proc;
    }
    queues[level].count = queues[level].count + 1;
}

/// Remove a process from its run queue
fn dequeue(level: usize) -> *mut process.Process {
    if queues[level].head == null {
        return null;
    }

    let proc: *mut process.Process = queues[level].head;
    queues[level].head = proc.*.next;

    if queues[level].head == null {
        queues[level].tail = null;
    }

    queues[level].count = queues[level].count - 1;
    proc.*.next = null;
    return proc;
}

/// Pick the highest-priority ready process
fn pick_next() -> *mut process.Process {
    for level in 0..NUM_PRIORITY_LEVELS {
        if queues[level].count > 0 {
            return dequeue(level);
        }
    }
    return null;
}

// =============================================================================
// Sleep / Wake
// =============================================================================

pub fn sleep(ms: u64) -> void {
    let current: *mut process.Process = process.get_current();
    if current == null {
        return;
    }

    current.*.state = process.STATE_SLEEPING;
    current.*.sleep_until = ticks + ms;
    schedule();
}

fn wake_sleepers() -> void {
    // Scan all processes for sleeping ones that should wake up
    // This is O(n) — could be optimized with a sorted sleep queue
    for i in 0..256 {
        let proc: *mut process.Process = process.get_by_pid(cast(u32, i));
        if proc != null && proc.*.state == process.STATE_SLEEPING {
            if ticks >= proc.*.sleep_until {
                proc.*.state = process.STATE_READY;
                enqueue(proc);
            }
        }
    }
}

/// Unblock a process (e.g., when IPC message arrives)
pub fn unblock(proc: *mut process.Process) -> void {
    if proc == null || proc.*.state != process.STATE_BLOCKED {
        return;
    }
    proc.*.state = process.STATE_READY;
    enqueue(proc);
}

// =============================================================================
// Priority Helpers
// =============================================================================

fn priority_to_level(priority: u32) -> usize {
    if priority < 64  { return 0; }
    if priority < 128 { return 1; }
    if priority < 192 { return 2; }
    return 3;
}

fn level_to_priority(level: usize) -> u32 {
    switch level {
        case 0: return 32;
        case 1: return 96;
        case 2: return 160;
        case 3: return 224;
        default: return 224;
    }
}

// =============================================================================
// Idle Loop
// =============================================================================
fn idle_loop() -> void {
    while true {
        asm { "hlt" : : : }  // Wait for interrupt
    }
}

// =============================================================================
// Debug / Statistics
// =============================================================================
pub fn get_ticks() -> u64 {
    return ticks;
}

pub fn print_stats() -> void {
    serial.println("Scheduler stats:");
    for i in 0..NUM_PRIORITY_LEVELS {
        serial.print("  Level ");
        serial.print_dec(i);
        serial.print(": ");
        serial.print_dec(queues[i].count);
        serial.println(" processes");
    }
}
