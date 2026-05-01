// =============================================================================
// glowieStopper Standard Library — Ring Buffer
// =============================================================================
// Lock-free single-producer single-consumer ring buffer.
// Used for I/O buffers, IPC queues, and driver data channels.
// =============================================================================

module lib.collections.ring;

import lib.core.mem;

// =============================================================================
// RingBuffer<T>
// =============================================================================
pub struct RingBuffer<T> {
    data:     *mut T,
    capacity: usize,      // Must be power of 2
    head:     volatile usize,  // Write position (producer)
    tail:     volatile usize,  // Read position (consumer)
}

impl RingBuffer<T> {
    // Initialize with pre-allocated buffer (capacity must be power of 2)
    pub fn init(self: *mut RingBuffer<T>, buffer: *mut T, capacity: usize) -> void {
        self.*.data = buffer;
        self.*.capacity = capacity;
        self.*.head = 0;
        self.*.tail = 0;
    }

    pub fn push(self: *mut RingBuffer<T>, item: T) -> bool {
        let next_head: usize = (self.*.head + 1) & (self.*.capacity - 1);
        if next_head == self.*.tail {
            return false;  // Full
        }
        (self.*.data + self.*.head).* = item;
        self.*.head = next_head;
        return true;
    }

    pub fn pop(self: *mut RingBuffer<T>) -> bool {
        if self.*.tail == self.*.head {
            return false;  // Empty
        }
        self.*.tail = (self.*.tail + 1) & (self.*.capacity - 1);
        return true;
    }

    pub fn peek(self: *RingBuffer<T>) -> *T {
        if self.*.tail == self.*.head {
            return null;  // Empty
        }
        return self.*.data + self.*.tail;
    }

    pub fn pop_get(self: *mut RingBuffer<T>, out: *mut T) -> bool {
        if self.*.tail == self.*.head {
            return false;
        }
        out.* = (self.*.data + self.*.tail).*;
        self.*.tail = (self.*.tail + 1) & (self.*.capacity - 1);
        return true;
    }

    pub fn len(self: *RingBuffer<T>) -> usize {
        if self.*.head >= self.*.tail {
            return self.*.head - self.*.tail;
        }
        return self.*.capacity - self.*.tail + self.*.head;
    }

    pub fn is_empty(self: *RingBuffer<T>) -> bool {
        return self.*.head == self.*.tail;
    }

    pub fn is_full(self: *RingBuffer<T>) -> bool {
        return ((self.*.head + 1) & (self.*.capacity - 1)) == self.*.tail;
    }

    pub fn clear(self: *mut RingBuffer<T>) -> void {
        self.*.head = 0;
        self.*.tail = 0;
    }

    pub fn available_space(self: *RingBuffer<T>) -> usize {
        return self.*.capacity - 1 - self.len();
    }
}
