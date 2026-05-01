// =============================================================================
// glowieStopper GUI — Window Management
// =============================================================================
// Window creation, focus, move, resize, Z-ordering.
// =============================================================================

module gui.wm.window;

import gui.wm.compositor;
import gui.event.event;
import lib.core.string;
import lib.core.mem;
import lib.core.types;

// =============================================================================
// Window
// =============================================================================
pub const MAX_WINDOWS: usize = 32;

pub struct Window {
    id:       u32,
    title:    [u8; 64],
    x:        i32,
    y:        i32,
    width:    u32,
    height:   u32,
    bg_color: u32,
    visible:  bool,
    focused:  bool,
    moving:   bool,
    // Content buffer
    buffer:   *mut u32,
    // Owner process
    owner_pid: u32,
    // Event queue
    events:  [event.GUIEvent; 32],
    ev_head: usize,
    ev_tail: usize,
}

let mut windows: [Window; 32];
let mut window_count: usize = 0;
let mut next_id: u32 = 1;
let mut focused_idx: usize = 0;

pub fn get_window_count() -> usize { return window_count; }

pub fn get_window(idx: usize) -> *Window {
    if idx >= window_count { return null; }
    return &windows[idx];
}

pub fn get_focused() -> *mut Window {
    if window_count == 0 { return null; }
    return &mut windows[focused_idx];
}

// =============================================================================
// Create / Destroy
// =============================================================================
pub fn create(title: *u8, x: i32, y: i32, w: u32, h: u32, pid: u32) -> u32 {
    if window_count >= MAX_WINDOWS { return 0; }

    let idx: usize = window_count;
    let win: *mut Window = &mut windows[idx];

    mem.zero(cast(*mut u8, win), sizeof(Window));
    win.*.id = next_id;
    next_id = next_id + 1;
    string.copy_n(&mut win.*.title[0], title, 63);
    win.*.x = x;
    win.*.y = y;
    win.*.width = w;
    win.*.height = h;
    win.*.bg_color = 0xFFFFFFFF;
    win.*.visible = true;
    win.*.focused = false;
    win.*.owner_pid = pid;
    win.*.buffer = null;
    win.*.ev_head = 0;
    win.*.ev_tail = 0;

    window_count = window_count + 1;

    focus(idx);
    compositor.invalidate_all();

    return win.*.id;
}

pub fn destroy(id: u32) -> void {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return; }

    // Shift windows down
    let mut i: usize = idx;
    while i + 1 < window_count {
        windows[i] = windows[i + 1];
        i = i + 1;
    }
    window_count = window_count - 1;

    if focused_idx >= window_count && window_count > 0 {
        focused_idx = window_count - 1;
    }

    compositor.invalidate_all();
}

// =============================================================================
// Focus & Z-order
// =============================================================================
pub fn focus(idx: usize) -> void {
    if idx >= window_count { return; }

    // Unfocus current
    if window_count > 0 {
        windows[focused_idx].focused = false;
    }

    // Raise to top: move window to end of array
    if idx < window_count - 1 {
        let tmp: Window = windows[idx];
        let mut i: usize = idx;
        while i + 1 < window_count {
            windows[i] = windows[i + 1];
            i = i + 1;
        }
        windows[window_count - 1] = tmp;
    }

    focused_idx = window_count - 1;
    windows[focused_idx].focused = true;
    compositor.invalidate_all();
}

pub fn focus_by_id(id: u32) -> void {
    let idx: usize = find_by_id(id);
    if idx < window_count {
        focus(idx);
    }
}

fn find_by_id(id: u32) -> usize {
    for i in 0..window_count {
        if windows[i].id == id {
            return i;
        }
    }
    return window_count;  // Not found
}

// =============================================================================
// Move / Resize
// =============================================================================
pub fn move_window(id: u32, x: i32, y: i32) -> void {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return; }

    compositor.invalidate(windows[idx].x, windows[idx].y,
                          windows[idx].width, windows[idx].height + 24);
    windows[idx].x = x;
    windows[idx].y = y;
    compositor.invalidate(x, y, windows[idx].width, windows[idx].height + 24);
}

pub fn resize(id: u32, w: u32, h: u32) -> void {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return; }
    windows[idx].width = w;
    windows[idx].height = h;
    compositor.invalidate_all();
}

// =============================================================================
// Hit Testing (for mouse dispatch)
// =============================================================================
pub fn hit_test(mx: i32, my: i32) -> u32 {
    // Top-to-bottom (reverse of draw order)
    let mut i: usize = window_count;
    while i > 0 {
        i = i - 1;
        let win: *Window = &windows[i];
        if !win.*.visible { continue; }

        if mx >= win.*.x && mx < win.*.x + cast(i32, win.*.width) &&
           my >= win.*.y && my < win.*.y + cast(i32, win.*.height) + 24 {
            return win.*.id;
        }
    }
    return 0;  // Desktop
}

pub fn is_in_title_bar(id: u32, mx: i32, my: i32) -> bool {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return false; }
    let win: *Window = &windows[idx];
    return my >= win.*.y && my < win.*.y + 24;
}

pub fn is_on_close(id: u32, mx: i32, my: i32) -> bool {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return false; }
    let win: *Window = &windows[idx];
    let close_x: i32 = win.*.x + cast(i32, win.*.width) - 24;
    return mx >= close_x && mx < close_x + 24 && my >= win.*.y && my < win.*.y + 24;
}

// =============================================================================
// Window Events
// =============================================================================
pub fn push_event(id: u32, ev: event.GUIEvent) -> void {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return; }

    let win: *mut Window = &mut windows[idx];
    let next_tail: usize = (win.*.ev_tail + 1) % 32;
    if next_tail == win.*.ev_head { return; }  // Queue full

    win.*.events[win.*.ev_tail] = ev;
    win.*.ev_tail = next_tail;
}

pub fn pop_event(id: u32, ev: *mut event.GUIEvent) -> bool {
    let idx: usize = find_by_id(id);
    if idx >= window_count { return false; }

    let win: *mut Window = &mut windows[idx];
    if win.*.ev_head == win.*.ev_tail { return false; }

    ev.* = win.*.events[win.*.ev_head];
    win.*.ev_head = (win.*.ev_head + 1) % 32;
    return true;
}
