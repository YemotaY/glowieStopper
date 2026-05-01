// =============================================================================
// glowieStopper Kernel — tFS (In-Memory Filesystem)
// =============================================================================
// Simple in-memory filesystem for initial use before disk filesystem.
// Files and directories backed by kernel heap memory.
// =============================================================================

module kernel.fs.tfs;

import kernel.fs.vfs;
import kernel.mem.heap;
import kernel.drivers.serial;
import lib.core.mem;
import lib.core.string;

// =============================================================================
// tFS File Data
// =============================================================================
struct FileData {
    data:     *mut u8,
    size:     usize,
    capacity: usize,
}

// =============================================================================
// Filesystem State
// =============================================================================
let mut tfs: vfs.Filesystem;
let mut root: vfs.VFSNode;
let mut next_inode: u64 = 1;
let mut initialized: bool = false;

// =============================================================================
// Filesystem Operations Implementation
// =============================================================================

fn tfs_open(node: *mut vfs.VFSNode, flags: u32) -> i32 {
    // Nothing special to do on open for in-memory FS
    return 0;
}

fn tfs_close(node: *mut vfs.VFSNode) -> i32 {
    return 0;
}

fn tfs_read(node: *mut vfs.VFSNode, offset: u64, buffer: *mut u8, size: usize) -> i64 {
    if node.*.type != vfs.NODE_FILE {
        return -1;
    }

    let fdata: *FileData = cast(*FileData, node.*.fs_data);
    if fdata == null {
        return 0;
    }

    let off: usize = cast(usize, offset);
    if off >= fdata.*.size {
        return 0;
    }

    let mut read_size: usize = size;
    if off + read_size > fdata.*.size {
        read_size = fdata.*.size - off;
    }

    mem.copy(buffer, fdata.*.data + off, read_size);
    return cast(i64, read_size);
}

fn tfs_write(node: *mut vfs.VFSNode, offset: u64, buffer: *u8, size: usize) -> i64 {
    if node.*.type != vfs.NODE_FILE {
        return -1;
    }

    let fdata: *mut FileData = cast(*mut FileData, node.*.fs_data);

    // Allocate file data if needed
    if fdata == null {
        let new_fdata: *mut FileData = cast(*mut FileData, heap.alloc(sizeof(FileData)));
        if new_fdata == null {
            return -1;
        }
        new_fdata.*.data = null;
        new_fdata.*.size = 0;
        new_fdata.*.capacity = 0;
        node.*.fs_data = cast(*mut void, new_fdata);
        fdata = new_fdata;
    }

    let off: usize = cast(usize, offset);
    let new_end: usize = off + size;

    // Grow buffer if needed
    if new_end > fdata.*.capacity {
        let new_cap: usize = new_end * 2;
        let new_data: *mut u8 = cast(*mut u8, heap.alloc(new_cap));
        if new_data == null {
            return -1;
        }

        if fdata.*.data != null && fdata.*.size > 0 {
            mem.copy(new_data, fdata.*.data, fdata.*.size);
            heap.free(cast(*mut void, fdata.*.data));
        }
        fdata.*.data = new_data;
        fdata.*.capacity = new_cap;
    }

    // Write data
    mem.copy(fdata.*.data + off, buffer, size);

    if new_end > fdata.*.size {
        fdata.*.size = new_end;
        node.*.size = cast(u64, new_end);
    }

    return cast(i64, size);
}

fn tfs_readdir(node: *mut vfs.VFSNode, index: usize) -> *mut vfs.VFSNode {
    if node.*.type != vfs.NODE_DIRECTORY {
        return null;
    }

    let mut child: *mut vfs.VFSNode = node.*.children;
    let mut i: usize = 0;

    while child != null {
        if i == index {
            return child;
        }
        child = child.*.next;
        i = i + 1;
    }

    return null;
}

fn tfs_finddir(node: *mut vfs.VFSNode, name: *u8) -> *mut vfs.VFSNode {
    if node.*.type != vfs.NODE_DIRECTORY {
        return null;
    }

    let mut child: *mut vfs.VFSNode = node.*.children;
    while child != null {
        if string.equal(&child.*.name[0], name) {
            return child;
        }
        child = child.*.next;
    }

    return null;
}

fn tfs_create(parent: *mut vfs.VFSNode, name: *u8, type: u32) -> *mut vfs.VFSNode {
    if parent.*.type != vfs.NODE_DIRECTORY {
        return null;
    }

    // Allocate new node
    let node: *mut vfs.VFSNode = cast(*mut vfs.VFSNode, heap.alloc(sizeof(vfs.VFSNode)));
    if node == null {
        return null;
    }
    mem.set(cast(*mut u8, node), 0, sizeof(vfs.VFSNode));

    string.copy_n(&mut node.*.name[0], name, 127);
    node.*.type    = type;
    node.*.size    = 0;
    node.*.inode   = next_inode;
    next_inode = next_inode + 1;
    node.*.mode    = 0x1FF;  // rwxrwxrwx
    node.*.fs      = &tfs;
    node.*.parent  = parent;
    node.*.children = null;
    node.*.next    = null;
    node.*.fs_data = null;

    // Add to parent's children list
    node.*.next = parent.*.children;
    parent.*.children = node;

    return node;
}

fn tfs_unlink(parent: *mut vfs.VFSNode, name: *u8) -> i32 {
    let mut prev: *mut vfs.VFSNode = null;
    let mut curr: *mut vfs.VFSNode = parent.*.children;

    while curr != null {
        if string.equal(&curr.*.name[0], name) {
            if prev == null {
                parent.*.children = curr.*.next;
            } else {
                prev.*.next = curr.*.next;
            }

            // Free file data if any
            if curr.*.fs_data != null {
                let fdata: *mut FileData = cast(*mut FileData, curr.*.fs_data);
                if fdata.*.data != null {
                    heap.free(cast(*mut void, fdata.*.data));
                }
                heap.free(cast(*mut void, fdata));
            }

            heap.free(cast(*mut void, curr));
            return 0;
        }
        prev = curr;
        curr = curr.*.next;
    }

    return -1;
}

fn tfs_stat(node: *mut vfs.VFSNode, buf: *mut vfs.FileStat) -> i32 {
    buf.*.inode = node.*.inode;
    buf.*.type  = node.*.type;
    buf.*.size  = node.*.size;
    buf.*.mode  = node.*.mode;
    return 0;
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Set up filesystem operations
    tfs.ops.open    = tfs_open;
    tfs.ops.close   = tfs_close;
    tfs.ops.read    = tfs_read;
    tfs.ops.write   = tfs_write;
    tfs.ops.readdir = tfs_readdir;
    tfs.ops.finddir = tfs_finddir;
    tfs.ops.create  = tfs_create;
    tfs.ops.unlink  = tfs_unlink;
    tfs.ops.stat    = tfs_stat;

    string.copy_n(&mut tfs.name[0], "tfs", 31);

    // Set up root directory
    mem.set(cast(*mut u8, &mut root), 0, sizeof(vfs.VFSNode));
    string.copy_n(&mut root.name[0], "/", 127);
    root.type     = vfs.NODE_DIRECTORY;
    root.inode    = 0;
    root.mode     = 0x1FF;
    root.fs       = &tfs;
    root.children = null;
    root.parent   = null;

    tfs.root = &mut root;

    // Create default directories
    tfs_create(&mut root, "bin", vfs.NODE_DIRECTORY);
    tfs_create(&mut root, "dev", vfs.NODE_DIRECTORY);
    tfs_create(&mut root, "etc", vfs.NODE_DIRECTORY);
    tfs_create(&mut root, "home", vfs.NODE_DIRECTORY);
    tfs_create(&mut root, "tmp", vfs.NODE_DIRECTORY);

    initialized = true;
    serial.println("    tFS: Root filesystem initialized.");
}

pub fn get_fs() -> *mut vfs.Filesystem {
    return &mut tfs;
}
