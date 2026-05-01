// =============================================================================
// glowieStopper Standard Library — Hash Map
// =============================================================================
// Open-addressing hash map with linear probing.
// Key type must be hashable. Uses FNV-1a for byte keys.
// =============================================================================

module lib.collections.map;

import lib.sys.syscall;
import lib.core.mem;
import lib.core.math;
import lib.core.string;

// =============================================================================
// Map Entry
// =============================================================================
const ENTRY_EMPTY:    u8 = 0;
const ENTRY_OCCUPIED: u8 = 1;
const ENTRY_DELETED:  u8 = 2;

struct MapEntry<K, V> {
    state: u8,
    key:   K,
    value: V,
}

// =============================================================================
// HashMap<K, V>
// =============================================================================
pub struct HashMap<K, V> {
    entries:  *mut MapEntry<K, V>,
    capacity: usize,
    len:      usize,
    hash_fn:  fn(key: *K) -> u64,
    eq_fn:    fn(a: *K, b: *K) -> bool,
}

impl HashMap<K, V> {
    pub fn new(hash: fn(key: *K) -> u64, eq: fn(a: *K, b: *K) -> bool) -> HashMap<K, V> {
        return HashMap<K, V> {
            entries:  null,
            capacity: 0,
            len:      0,
            hash_fn:  hash,
            eq_fn:    eq,
        };
    }

    pub fn destroy(self: *mut HashMap<K, V>) -> void {
        if self.*.entries != null {
            syscall.free(cast(*mut void, self.*.entries));
            self.*.entries = null;
        }
        self.*.capacity = 0;
        self.*.len = 0;
    }

    pub fn put(self: *mut HashMap<K, V>, key: K, value: V) -> void {
        // Grow if load factor exceeds 70%
        if self.*.capacity == 0 || (self.*.len + 1) * 10 > self.*.capacity * 7 {
            self.grow();
        }

        let hash: u64 = self.*.hash_fn(&key);
        let mut idx: usize = cast(usize, hash) % self.*.capacity;

        while true {
            let entry: *mut MapEntry<K, V> = self.*.entries + idx;

            if entry.*.state == ENTRY_EMPTY || entry.*.state == ENTRY_DELETED {
                entry.*.state = ENTRY_OCCUPIED;
                entry.*.key = key;
                entry.*.value = value;
                self.*.len = self.*.len + 1;
                return;
            }

            if entry.*.state == ENTRY_OCCUPIED && self.*.eq_fn(&entry.*.key, &key) {
                // Update existing
                entry.*.value = value;
                return;
            }

            idx = (idx + 1) % self.*.capacity;
        }
    }

    pub fn get(self: *HashMap<K, V>, key: *K) -> *V {
        if self.*.capacity == 0 { return null; }

        let hash: u64 = self.*.hash_fn(key);
        let mut idx: usize = cast(usize, hash) % self.*.capacity;
        let mut probes: usize = 0;

        while probes < self.*.capacity {
            let entry: *MapEntry<K, V> = self.*.entries + idx;

            if entry.*.state == ENTRY_EMPTY {
                return null;
            }

            if entry.*.state == ENTRY_OCCUPIED && self.*.eq_fn(&entry.*.key, key) {
                return &entry.*.value;
            }

            idx = (idx + 1) % self.*.capacity;
            probes = probes + 1;
        }

        return null;
    }

    pub fn contains(self: *HashMap<K, V>, key: *K) -> bool {
        return self.get(key) != null;
    }

    pub fn remove(self: *mut HashMap<K, V>, key: *K) -> bool {
        if self.*.capacity == 0 { return false; }

        let hash: u64 = self.*.hash_fn(key);
        let mut idx: usize = cast(usize, hash) % self.*.capacity;
        let mut probes: usize = 0;

        while probes < self.*.capacity {
            let entry: *mut MapEntry<K, V> = self.*.entries + idx;

            if entry.*.state == ENTRY_EMPTY {
                return false;
            }

            if entry.*.state == ENTRY_OCCUPIED && self.*.eq_fn(&entry.*.key, key) {
                entry.*.state = ENTRY_DELETED;
                self.*.len = self.*.len - 1;
                return true;
            }

            idx = (idx + 1) % self.*.capacity;
            probes = probes + 1;
        }

        return false;
    }

    pub fn clear(self: *mut HashMap<K, V>) -> void {
        for i in 0..self.*.capacity {
            (self.*.entries + i).*.state = ENTRY_EMPTY;
        }
        self.*.len = 0;
    }

    pub fn is_empty(self: *HashMap<K, V>) -> bool {
        return self.*.len == 0;
    }

    fn grow(self: *mut HashMap<K, V>) -> void {
        let new_cap: usize = if self.*.capacity == 0 { 16 } else { self.*.capacity * 2 };
        let old_entries: *mut MapEntry<K, V> = self.*.entries;
        let old_cap: usize = self.*.capacity;

        // Allocate new table
        let new_size: usize = new_cap * sizeof(MapEntry<K, V>);
        self.*.entries = cast(*mut MapEntry<K, V>, syscall.alloc(new_size));
        self.*.capacity = new_cap;
        self.*.len = 0;

        // Zero new entries
        mem.zero(cast(*mut u8, self.*.entries), new_size);

        // Reinsert old entries
        if old_entries != null {
            for i in 0..old_cap {
                let entry: *MapEntry<K, V> = old_entries + i;
                if entry.*.state == ENTRY_OCCUPIED {
                    self.put(entry.*.key, entry.*.value);
                }
            }
            syscall.free(cast(*mut void, old_entries));
        }
    }
}

// =============================================================================
// Convenience: String-keyed map helpers
// =============================================================================
pub fn hash_str_key(key: *[u8; 128]) -> u64 {
    return math.hash_str(&key.*[0]);
}

pub fn eq_str_key(a: *[u8; 128], b: *[u8; 128]) -> bool {
    return string.equal(&a.*[0], &b.*[0]);
}
