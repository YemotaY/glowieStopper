// =============================================================================
// glowieStopper Kernel — IPC: Message Passing
// =============================================================================
// Synchronous and asynchronous message passing between processes.
//
// Message types:
//   - SEND: Blocking send (waits for receiver to accept)
//   - SEND_ASYNC: Non-blocking send (queues message)
//   - RECEIVE: Blocking receive (waits for message)
//   - RECEIVE_ASYNC: Non-blocking receive (returns immediately)
//   - REPLY: Reply to a received message
// =============================================================================

module kernel.ipc.message;

import kernel.proc.process;
import kernel.proc.scheduler;
import kernel.mem.heap;
import kernel.drivers.serial;
import lib.core.mem;

// =============================================================================
// Message Structure
// =============================================================================
pub const MSG_MAX_DATA: usize = 256;

pub struct Message {
    sender_pid:   u32,
    receiver_pid: u32,
    type:         u32,
    length:       usize,        // Length of data payload
    data:         [u8; 256],    // Inline data buffer
    next:         *mut Message, // Next message in queue
}

// Message types
pub const MSG_TYPE_DATA:    u32 = 1;
pub const MSG_TYPE_SIGNAL:  u32 = 2;
pub const MSG_TYPE_REQUEST: u32 = 3;
pub const MSG_TYPE_REPLY:   u32 = 4;

// =============================================================================
// Message Queue (per process)
// =============================================================================
pub struct MessageQueue {
    head:  *mut Message,
    tail:  *mut Message,
    count: usize,
    max:   usize,         // Maximum queue depth
}

const MAX_QUEUE_DEPTH: usize = 64;

// Per-process message queues (indexed by PID)
const MAX_QUEUES: usize = 256;
let mut queues: [MessageQueue; 256];
let mut initialized: bool = false;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    for i in 0..MAX_QUEUES {
        queues[i].head  = null;
        queues[i].tail  = null;
        queues[i].count = 0;
        queues[i].max   = MAX_QUEUE_DEPTH;
    }
    initialized = true;
}

// =============================================================================
// Send Operations
// =============================================================================

/// Asynchronous send: queue a message for the target process.
/// Returns 0 on success, -1 on failure.
pub fn send(target_pid: u32, type: u32, data: *u8, length: usize) -> i32 {
    if cast(usize, target_pid) >= MAX_QUEUES {
        return -1;
    }

    let queue: *mut MessageQueue = &mut queues[cast(usize, target_pid)];

    // Check queue capacity
    if queue.*.count >= queue.*.max {
        return -1;  // Queue full
    }

    // Allocate message
    let msg: *mut Message = cast(*mut Message, heap.alloc(sizeof(Message)));
    if msg == null {
        return -1;
    }

    // Fill in message
    let current: *mut process.Process = process.get_current();
    msg.*.sender_pid   = current.*.pid;
    msg.*.receiver_pid = target_pid;
    msg.*.type         = type;

    // Copy data (bounded)
    if length > MSG_MAX_DATA {
        msg.*.length = MSG_MAX_DATA;
    } else {
        msg.*.length = length;
    }
    if data != null && msg.*.length > 0 {
        mem.copy(&mut msg.*.data[0], data, msg.*.length);
    }

    msg.*.next = null;

    // Enqueue
    if queue.*.tail == null {
        queue.*.head = msg;
        queue.*.tail = msg;
    } else {
        queue.*.tail.*.next = msg;
        queue.*.tail = msg;
    }
    queue.*.count = queue.*.count + 1;

    // Wake up receiver if blocked
    let target: *mut process.Process = process.get_by_pid(target_pid);
    if target != null && target.*.state == process.STATE_BLOCKED {
        scheduler.unblock(target);
    }

    return 0;
}

/// Blocking send: sends message and waits for a reply.
pub fn send_sync(target_pid: u32, type: u32, data: *u8, length: usize,
                 reply_buf: *mut u8, reply_max: usize) -> i32 {
    // Send the message
    let result: i32 = send(target_pid, type, data, length);
    if result < 0 {
        return result;
    }

    // Block until we get a reply
    let current: *mut process.Process = process.get_current();
    current.*.state = process.STATE_BLOCKED;
    scheduler.yield_cpu();

    // When we wake up, check for reply in our queue
    let reply: *mut Message = receive_from(target_pid);
    if reply != null {
        let copy_len: usize = reply.*.length;
        if copy_len > reply_max {
            copy_len = reply_max;
        }
        mem.copy(reply_buf, &reply.*.data[0], copy_len);
        let ret: i32 = cast(i32, copy_len);
        heap.free(cast(*mut void, reply));
        return ret;
    }

    return -1;
}

// =============================================================================
// Receive Operations
// =============================================================================

/// Blocking receive: waits for any message.
pub fn receive(msg_out: *mut Message) -> i32 {
    let current: *mut process.Process = process.get_current();
    let pid: u32 = current.*.pid;
    let queue: *mut MessageQueue = &mut queues[cast(usize, pid)];

    // Wait for message
    while queue.*.count == 0 {
        current.*.state = process.STATE_BLOCKED;
        scheduler.yield_cpu();
    }

    // Dequeue
    let msg: *mut Message = queue.*.head;
    queue.*.head = msg.*.next;
    if queue.*.head == null {
        queue.*.tail = null;
    }
    queue.*.count = queue.*.count - 1;

    // Copy to output
    mem.copy(cast(*mut u8, msg_out), cast(*u8, msg), sizeof(Message));
    heap.free(cast(*mut void, msg));

    return 0;
}

/// Non-blocking receive: returns null if no messages.
pub fn try_receive() -> *mut Message {
    let current: *mut process.Process = process.get_current();
    let pid: u32 = current.*.pid;
    let queue: *mut MessageQueue = &mut queues[cast(usize, pid)];

    if queue.*.count == 0 {
        return null;
    }

    let msg: *mut Message = queue.*.head;
    queue.*.head = msg.*.next;
    if queue.*.head == null {
        queue.*.tail = null;
    }
    queue.*.count = queue.*.count - 1;

    return msg;
}

/// Receive from specific sender
fn receive_from(sender_pid: u32) -> *mut Message {
    let current: *mut process.Process = process.get_current();
    let pid: u32 = current.*.pid;
    let queue: *mut MessageQueue = &mut queues[cast(usize, pid)];

    let mut prev: *mut Message = null;
    let mut curr: *mut Message = queue.*.head;

    while curr != null {
        if curr.*.sender_pid == sender_pid {
            // Remove from queue
            if prev == null {
                queue.*.head = curr.*.next;
            } else {
                prev.*.next = curr.*.next;
            }
            if curr == queue.*.tail {
                queue.*.tail = prev;
            }
            queue.*.count = queue.*.count - 1;
            curr.*.next = null;
            return curr;
        }
        prev = curr;
        curr = curr.*.next;
    }

    return null;
}

// =============================================================================
// Reply
// =============================================================================

pub fn reply(original: *Message, data: *u8, length: usize) -> i32 {
    return send(original.*.sender_pid, MSG_TYPE_REPLY, data, length);
}
