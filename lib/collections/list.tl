// =============================================================================
// glowieStopper Standard Library — Dynamic List (Vector)
// =============================================================================
// Growable array backed by heap allocation.
// =============================================================================

module lib.collections.list;

import lib.sys.syscall;
import lib.core.mem;

// =============================================================================
// List<T> — Generic growable array
// =============================================================================
// Since tLang generics expand at compile time, this is a
// type-parameterized template.
// =============================================================================

pub struct List<T> {
    data:     *mut T,
    len:      usize,
    capacity: usize,
}

impl List<T> {
    pub fn new() -> List<T> {
        return List<T> {
            data:     null,
            len:      0,
            capacity: 0,
        };
    }

    pub fn with_capacity(cap: usize) -> List<T> {
        let mut list: List<T> = List.new();
        list.reserve(cap);
        return list;
    }

    pub fn destroy(self: *mut List<T>) -> void {
        if self.*.data != null {
            syscall.free(cast(*mut void, self.*.data));
            self.*.data = null;
        }
        self.*.len = 0;
        self.*.capacity = 0;
    }

    pub fn push(self: *mut List<T>, item: T) -> void {
        if self.*.len >= self.*.capacity {
            self.grow();
        }
        (self.*.data + self.*.len).* = item;
        self.*.len = self.*.len + 1;
    }

    pub fn pop(self: *mut List<T>) -> T {
        // Caller must ensure list is non-empty
        self.*.len = self.*.len - 1;
        return (self.*.data + self.*.len).*;
    }

    pub fn get(self: *List<T>, index: usize) -> *T {
        return self.*.data + index;
    }

    pub fn set(self: *mut List<T>, index: usize, item: T) -> void {
        (self.*.data + index).* = item;
    }

    pub fn clear(self: *mut List<T>) -> void {
        self.*.len = 0;
    }

    pub fn is_empty(self: *List<T>) -> bool {
        return self.*.len == 0;
    }

    pub fn last(self: *List<T>) -> *T {
        if self.*.len == 0 { return null; }
        return self.*.data + (self.*.len - 1);
    }

    pub fn reserve(self: *mut List<T>, min_cap: usize) -> void {
        if min_cap <= self.*.capacity {
            return;
        }
        self.realloc(min_cap);
    }

    pub fn remove(self: *mut List<T>, index: usize) -> T {
        let item: T = (self.*.data + index).*;

        // Shift elements left
        let mut i: usize = index;
        while i < self.*.len - 1 {
            (self.*.data + i).* = (self.*.data + i + 1).*;
            i = i + 1;
        }
        self.*.len = self.*.len - 1;

        return item;
    }

    pub fn insert(self: *mut List<T>, index: usize, item: T) -> void {
        if self.*.len >= self.*.capacity {
            self.grow();
        }

        // Shift elements right
        let mut i: usize = self.*.len;
        while i > index {
            (self.*.data + i).* = (self.*.data + i - 1).*;
            i = i - 1;
        }
        (self.*.data + index).* = item;
        self.*.len = self.*.len + 1;
    }

    fn grow(self: *mut List<T>) -> void {
        let new_cap: usize = if self.*.capacity == 0 { 8 } else { self.*.capacity * 2 };
        self.realloc(new_cap);
    }

    fn realloc(self: *mut List<T>, new_cap: usize) -> void {
        let new_size: usize = new_cap * sizeof(T);
        let new_data: *mut T = cast(*mut T, syscall.alloc(new_size));

        if self.*.data != null && self.*.len > 0 {
            mem.copy(
                cast(*mut u8, new_data),
                cast(*u8, self.*.data),
                self.*.len * sizeof(T)
            );
            syscall.free(cast(*mut void, self.*.data));
        }

        self.*.data = new_data;
        self.*.capacity = new_cap;
    }
}
