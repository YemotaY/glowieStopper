// =============================================================================
// glowieStopper GUI — Desktop
// =============================================================================
// Main desktop loop, dispatches input events to windows.
// =============================================================================

module gui.wm.desktop;

import gui.wm.compositor;
import gui.wm.window;
import gui.event.event;
import gui.fb.framebuffer;
import kernel.drivers.keyboard;
import kernel.drivers.mouse;

let mut running: bool = true;
let mut drag_id: u32 = 0;
let mut drag_off_x: i32 = 0;
let mut drag_off_y: i32 = 0;

pub fn init(fb_addr: *mut u32, w: u32, h: u32, pitch: u32) -> void {
    framebuffer.init(fb_addr, w, h, pitch, 32);
    compositor.init(w, h);
}

pub fn run() -> void {
    while running {
        process_keyboard();
        process_mouse();
        compositor.compose();
    }
}

pub fn stop() -> void {
    running = false;
}

fn process_keyboard() -> void {
    let mut key_ev: keyboard.KeyEvent;
    while keyboard.pop_event(&mut key_ev) {
        let focused: *mut window.Window = window.get_focused();
        if focused == null { continue; }

        let mut gui_ev: event.GUIEvent;
        gui_ev.type = if key_ev.pressed { event.EVT_KEY_DOWN } else { event.EVT_KEY_UP };
        gui_ev.key.scancode = key_ev.scancode;
        gui_ev.key.ascii = key_ev.ascii;
        gui_ev.key.modifiers = 0;
        if key_ev.shift { gui_ev.key.modifiers = gui_ev.key.modifiers | 1; }
        if key_ev.ctrl  { gui_ev.key.modifiers = gui_ev.key.modifiers | 2; }
        if key_ev.alt   { gui_ev.key.modifiers = gui_ev.key.modifiers | 4; }

        window.push_event(focused.*.id, gui_ev);
    }
}

fn process_mouse() -> void {
    let mut mouse_ev: mouse.MouseEvent;
    while mouse.pop_event(&mut mouse_ev) {
        compositor.set_mouse(cast(i32, mouse_ev.x), cast(i32, mouse_ev.y));

        let mx: i32 = cast(i32, mouse_ev.x);
        let my: i32 = cast(i32, mouse_ev.y);

        // Handle dragging
        if drag_id != 0 {
            if mouse_ev.buttons & 1 != 0 {
                window.move_window(drag_id, mx - drag_off_x, my - drag_off_y);
            } else {
                drag_id = 0;
            }
            continue;
        }

        // Hit test
        let hit_id: u32 = window.hit_test(mx, my);

        if mouse_ev.buttons & 1 != 0 {
            if hit_id != 0 {
                window.focus_by_id(hit_id);

                if window.is_on_close(hit_id, mx, my) {
                    window.destroy(hit_id);
                } else if window.is_in_title_bar(hit_id, mx, my) {
                    let idx: usize = 0;  // Already focused → top
                    let win: *window.Window = window.get_window(window.get_window_count() - 1);
                    if win != null {
                        drag_id = hit_id;
                        drag_off_x = mx - win.*.x;
                        drag_off_y = my - win.*.y;
                    }
                } else {
                    // Click in client area
                    let mut gui_ev: event.GUIEvent;
                    gui_ev.type = event.EVT_MOUSE_DOWN;
                    gui_ev.mouse.x = mx;
                    gui_ev.mouse.y = my;
                    gui_ev.mouse.button = 1;
                    window.push_event(hit_id, gui_ev);
                }
            }
        }

        if mouse_ev.buttons == 0 && hit_id != 0 {
            // Mouse move over window
            let mut gui_ev: event.GUIEvent;
            gui_ev.type = event.EVT_MOUSE_MOVE;
            gui_ev.mouse.x = mx;
            gui_ev.mouse.y = my;
            gui_ev.mouse.button = 0;
            window.push_event(hit_id, gui_ev);
        }
    }
}
