// =============================================================================
// glowieStopper Tests — Scheduler
// =============================================================================

module test.kernel.test_scheduler;

import test.framework.test;
import kernel.proc.process;
import kernel.proc.scheduler;

pub fn run() -> void {
    test.begin("Scheduler (MLFQ)");

    // Create test processes
    let pid1: u32 = process.create("test_proc_1");
    test.assert_true(pid1 != 0, "create process 1");

    let pid2: u32 = process.create("test_proc_2");
    test.assert_true(pid2 != 0, "create process 2");
    test.assert_true(pid1 != pid2, "unique PIDs");

    // Both should start in highest priority queue
    let pcb1: *process.PCB = process.get_by_pid(pid1);
    test.assert_true(pcb1 != null, "PCB1 exists");
    test.assert_eq_u8(pcb1.*.state, process.STATE_READY, "process 1 is READY");

    // Schedule should pick a process
    let next: u32 = scheduler.schedule();
    test.assert_true(next == pid1 || next == pid2, "scheduler picks a ready process");

    // Tick should cause demotion after quantum expires
    for i in 0..10 {
        scheduler.tick();
    }

    test.end();
}
