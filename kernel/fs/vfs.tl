// =============================================================================
// glowieStopper Kernel — Virtual File System (VFS)
// =============================================================================
// Abstract file system interface that concrete filesystems implement.
// Provides a unified API for file operations.
// =============================================================================

module kernel.fs.vfs;

import kernel.mem.heap;
import kernel.drivers.serial;
import lib.core.string;
import lib.core.mem;

// =============================================================================
// VFS Types
// =============================================================================

pub const NODE_FILE:      u32 = 1;
pub const NODE_DIRECTORY: u32 = 2;
pub const NODE_SYMLINK:   u32 = 3;
pub const NODE_DEVICE:    u32 = 4;
pub const NODE_PIPE:      u32 = 5;

pub const O_RDONLY: u32 = 0x01;
pub const O_WRONLY: u32 = 0x02;
pub const O_RDWR:   u32 = 0x03;
pub const O_CREATE: u32 = 0x04;
pub const O_TRUNC:  u32 = 0x08;
pub const O_APPEND: u32 = 0x10;

pub const SEEK_SET: u32 = 0;
pub const SEEK_CUR: u32 = 1;
pub const SEEK_END: u32 = 2;

// =============================================================================
// VFS Node (inode equivalent)
// =============================================================================
pub struct VFSNode {
    name:      [u8; 128],
    type:      u32,
    size:      u64,
    inode:     u64,
    mode:      u32,        // Permissions

    // Filesystem operations
    fs:        *Filesystem,

    // Directory children
    children:  *mut VFSNode,
    next:      *mut VFSNode,  // Next sibling
    parent:    *mut VFSNode,

    // Internal data (filesystem-specific)
    fs_data:   *mut void,
}

// =============================================================================
// File Handle (open file descriptor)
// =============================================================================
pub struct FileHandle {
    node:      *mut VFSNode,
    flags:     u32,
    offset:    u64,
    ref_count: u32,
}

// =============================================================================
// Filesystem Operations Interface
// =============================================================================
pub struct FilesystemOps {
    open:     fn(node: *mut VFSNode, flags: u32) -> i32,
    close:    fn(node: *mut VFSNode) -> i32,
    read:     fn(node: *mut VFSNode, offset: u64, buffer: *mut u8, size: usize) -> i64,
    write:    fn(node: *mut VFSNode, offset: u64, buffer: *u8, size: usize) -> i64,
    readdir:  fn(node: *mut VFSNode, index: usize) -> *mut VFSNode,
    finddir:  fn(node: *mut VFSNode, name: *u8) -> *mut VFSNode,
    create:   fn(parent: *mut VFSNode, name: *u8, type: u32) -> *mut VFSNode,
    unlink:   fn(parent: *mut VFSNode, name: *u8) -> i32,
    stat:     fn(node: *mut VFSNode, buf: *mut FileStat) -> i32,
}

pub struct Filesystem {
    name:    [u8; 32],
    ops:     FilesystemOps,
    root:    *mut VFSNode,
}

pub struct FileStat {
    inode:   u64,
    type:    u32,
    size:    u64,
    mode:    u32,
}

// =============================================================================
// State
// =============================================================================
let mut root_node: *mut VFSNode = null;

// Mount table
const MAX_MOUNTS: usize = 16;
struct MountPoint {
    path:   [u8; 128],
    fs:     *mut Filesystem,
    active: bool,
}
let mut mounts: [MountPoint; 16];
let mut mount_count: usize = 0;

// Open file handles
const MAX_HANDLES: usize = 256;
let mut handles: [FileHandle; 256];
let mut handle_used: [bool; 256];

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    mount_count = 0;

    for i in 0..MAX_HANDLES {
        handle_used[i] = false;
    }

    for i in 0..MAX_MOUNTS {
        mounts[i].active = false;
    }

    serial.println("    VFS initialized.");
}

// =============================================================================
// Mount
// =============================================================================
pub fn mount(path: *u8, fs: *mut Filesystem) -> i32 {
    if mount_count >= MAX_MOUNTS {
        return -1;
    }

    let idx: usize = mount_count;
    string.copy_n(&mut mounts[idx].path[0], path, 127);
    mounts[idx].fs = fs;
    mounts[idx].active = true;
    mount_count = mount_count + 1;

    // If mounting root, set root node
    if string.equal(path, "/") {
        root_node = fs.*.root;
    }

    serial.print("    Mounted ");
    serial.print(&fs.*.name[0]);
    serial.print(" at ");
    serial.println(path);

    return 0;
}

// =============================================================================
// File Operations
// =============================================================================

pub fn open(path: *u8, flags: u32) -> i32 {
    // Resolve path to VFS node
    let node: *mut VFSNode = resolve_path(path);

    // If not found and CREATE flag, create it
    if node == null {
        if (flags & O_CREATE) != 0 {
            node = create_at_path(path, NODE_FILE);
            if node == null {
                return -1;
            }
        } else {
            return -1;
        }
    }

    // Allocate file handle
    let fd: i32 = alloc_handle();
    if fd < 0 {
        return -1;
    }

    handles[cast(usize, fd)].node = node;
    handles[cast(usize, fd)].flags = flags;
    handles[cast(usize, fd)].offset = 0;
    handles[cast(usize, fd)].ref_count = 1;

    // Call filesystem open
    if node.*.fs != null {
        node.*.fs.*.ops.open(node, flags);
    }

    return fd;
}

pub fn close(fd: i32) -> i32 {
    if fd < 0 || cast(usize, fd) >= MAX_HANDLES || !handle_used[cast(usize, fd)] {
        return -1;
    }

    let handle: *mut FileHandle = &mut handles[cast(usize, fd)];
    handle.*.ref_count = handle.*.ref_count - 1;

    if handle.*.ref_count == 0 {
        if handle.*.node.*.fs != null {
            handle.*.node.*.fs.*.ops.close(handle.*.node);
        }
        handle_used[cast(usize, fd)] = false;
    }

    return 0;
}

pub fn read(fd: i32, buffer: *mut u8, size: usize) -> i64 {
    if fd < 0 || cast(usize, fd) >= MAX_HANDLES || !handle_used[cast(usize, fd)] {
        return -1;
    }

    let handle: *mut FileHandle = &mut handles[cast(usize, fd)];
    let node: *mut VFSNode = handle.*.node;

    if node.*.fs == null {
        return -1;
    }

    let bytes_read: i64 = node.*.fs.*.ops.read(node, handle.*.offset, buffer, size);
    if bytes_read > 0 {
        handle.*.offset = handle.*.offset + cast(u64, bytes_read);
    }

    return bytes_read;
}

pub fn write(fd: i32, buffer: *u8, size: usize) -> i64 {
    if fd < 0 || cast(usize, fd) >= MAX_HANDLES || !handle_used[cast(usize, fd)] {
        return -1;
    }

    let handle: *mut FileHandle = &mut handles[cast(usize, fd)];
    let node: *mut VFSNode = handle.*.node;

    if node.*.fs == null {
        return -1;
    }

    if (handle.*.flags & O_APPEND) != 0 {
        handle.*.offset = node.*.size;
    }

    let bytes_written: i64 = node.*.fs.*.ops.write(node, handle.*.offset, buffer, size);
    if bytes_written > 0 {
        handle.*.offset = handle.*.offset + cast(u64, bytes_written);
    }

    return bytes_written;
}

pub fn seek(fd: i32, offset: i64, whence: u32) -> i64 {
    if fd < 0 || cast(usize, fd) >= MAX_HANDLES || !handle_used[cast(usize, fd)] {
        return -1;
    }

    let handle: *mut FileHandle = &mut handles[cast(usize, fd)];

    switch whence {
        case SEEK_SET: {
            handle.*.offset = cast(u64, offset);
        }
        case SEEK_CUR: {
            handle.*.offset = cast(u64, cast(i64, handle.*.offset) + offset);
        }
        case SEEK_END: {
            handle.*.offset = cast(u64, cast(i64, handle.*.node.*.size) + offset);
        }
        default: {
            return -1;
        }
    }

    return cast(i64, handle.*.offset);
}

pub fn stat(path: *u8, buf: *mut FileStat) -> i32 {
    let node: *mut VFSNode = resolve_path(path);
    if node == null {
        return -1;
    }

    buf.*.inode = node.*.inode;
    buf.*.type  = node.*.type;
    buf.*.size  = node.*.size;
    buf.*.mode  = node.*.mode;

    return 0;
}

// =============================================================================
// Path Resolution
// =============================================================================

fn resolve_path(path: *u8) -> *mut VFSNode {
    if root_node == null {
        return null;
    }

    // Start from root
    if (path + 0).* != '/' {
        return null;  // Only absolute paths for now
    }

    let mut current: *mut VFSNode = root_node;
    let mut i: usize = 1;  // Skip leading '/'

    let mut component: [u8; 128];
    let mut comp_len: usize = 0;

    while (path + i).* != 0 {
        if (path + i).* == '/' {
            if comp_len > 0 {
                component[comp_len] = 0;
                current = find_child(current, &component[0]);
                if current == null {
                    return null;
                }
                comp_len = 0;
            }
        } else {
            if comp_len < 127 {
                component[comp_len] = (path + i).*;
                comp_len = comp_len + 1;
            }
        }
        i = i + 1;
    }

    // Handle last component
    if comp_len > 0 {
        component[comp_len] = 0;
        current = find_child(current, &component[0]);
    }

    return current;
}

fn find_child(parent: *mut VFSNode, name: *u8) -> *mut VFSNode {
    if parent == null || parent.*.type != NODE_DIRECTORY {
        return null;
    }

    // Use filesystem's finddir if available
    if parent.*.fs != null {
        return parent.*.fs.*.ops.finddir(parent, name);
    }

    // Fallback: linear search in children
    let mut child: *mut VFSNode = parent.*.children;
    while child != null {
        if string.equal(&child.*.name[0], name) {
            return child;
        }
        child = child.*.next;
    }
    return null;
}

fn create_at_path(path: *u8, type: u32) -> *mut VFSNode {
    // Find parent directory
    // TODO: Split path into parent + name, then call create
    return null;
}

// =============================================================================
// Handle Allocation
// =============================================================================

fn alloc_handle() -> i32 {
    for i in 0..MAX_HANDLES {
        if !handle_used[i] {
            handle_used[i] = true;
            return cast(i32, i);
        }
    }
    return -1;
}
