// =============================================================================
// glowieStopper GUI — Window Manager Compositor
// =============================================================================
// Composites all windows and the desktop into the framebuffer.
// Uses back-buffer + dirty rect tracking for efficient updates.
// =============================================================================

module gui.wm.compositor;

import gui.fb.framebuffer;
import gui.render.canvas;
import gui.render.bitmap;
import gui.wm.window;
import lib.core.mem;

// =============================================================================
// Compositor State
// =============================================================================
const MAX_DIRTY: usize = 64;

struct DirtyRect {
    x: i32,
    y: i32,
    w: u32,
    h: u32,
}

let mut back_buffer: [u32; 786432];  // 1024*768 max
let mut dirty_rects: [DirtyRect; 64];
let mut dirty_count: usize = 0;
let mut needs_full_redraw: bool = true;

let mut mouse_x: i32 = 512;
let mut mouse_y: i32 = 384;
let mut screen_w: u32 = 1024;
let mut screen_h: u32 = 768;

pub fn init(w: u32, h: u32) -> void {
    screen_w = w;
    screen_h = h;
    needs_full_redraw = true;
    dirty_count = 0;
}

pub fn set_mouse(x: i32, y: i32) -> void {
    // Mark old + new cursor positions dirty
    invalidate(mouse_x, mouse_y, 16, 20);
    mouse_x = x;
    mouse_y = y;
    invalidate(mouse_x, mouse_y, 16, 20);
}

pub fn invalidate(x: i32, y: i32, w: u32, h: u32) -> void {
    if dirty_count < MAX_DIRTY {
        dirty_rects[dirty_count].x = x;
        dirty_rects[dirty_count].y = y;
        dirty_rects[dirty_count].w = w;
        dirty_rects[dirty_count].h = h;
        dirty_count = dirty_count + 1;
    } else {
        needs_full_redraw = true;
    }
}

pub fn invalidate_all() -> void {
    needs_full_redraw = true;
}

// =============================================================================
// Compose & Present
// =============================================================================
pub fn compose() -> void {
    let mut cv: canvas.Canvas = canvas.from_buffer(&mut back_buffer[0], screen_w, screen_h);

    if needs_full_redraw {
        compose_full(&mut cv);
        needs_full_redraw = false;
    } else if dirty_count > 0 {
        compose_full(&mut cv);  // Simplified: always full for correctness
    }

    dirty_count = 0;

    // Draw mouse cursor on top
    bitmap.draw_cursor(&mut cv, mouse_x, mouse_y);

    // Present: copy back buffer to framebuffer
    let fb: *framebuffer.Framebuffer = framebuffer.get();
    let line_bytes: usize = cast(usize, screen_w) * 4;
    let mut y: u32 = 0;
    while y < screen_h {
        mem.copy(
            cast(*mut u8, fb.*.address) + cast(usize, y) * cast(usize, fb.*.pitch),
            cast(*u8, &back_buffer[cast(usize, y) * cast(usize, screen_w)]),
            line_bytes
        );
        y = y + 1;
    }
}

fn compose_full(cv: *mut canvas.Canvas) -> void {
    // 1. Draw desktop background
    canvas.clear(cv, 0xFF2B5797);  // glowieStopper blue

    // 2. Draw taskbar
    canvas.fill_rect(cv, 0, cast(i32, screen_h) - 32, screen_w, 32, 0xFF1E1E1E);
    canvas.hline(cv, 0, cast(i32, screen_h) - 32, screen_w, 0xFF3E3E3E);

    // "t" text on taskbar
    canvas.draw_text(cv, 8, cast(i32, screen_h) - 24, "glowieStopper", 0xFFFFFFFF, 0xFF1E1E1E);

    // 3. Draw windows (bottom to top)
    let mut i: usize = 0;
    let count: usize = window.get_window_count();
    while i < count {
        let win: *window.Window = window.get_window(i);
        if win != null && win.*.visible {
            draw_window(cv, win);
        }
        i = i + 1;
    }
}

fn draw_window(cv: *mut canvas.Canvas, win: *window.Window) -> void {
    let x: i32 = win.*.x;
    let y: i32 = win.*.y;
    let w: u32 = win.*.width;
    let h: u32 = win.*.height;

    // Window shadow (2px offset)
    canvas.fill_rect(cv, x + 2, y + 2, w, h + 24, 0x40000000);

    // Title bar
    let title_color: u32 = if win.*.focused { 0xFF0078D7 } else { 0xFF6D6D6D };
    canvas.fill_rect(cv, x, y, w, 24, title_color);

    // Title text
    canvas.draw_text(cv, x + 8, y + 8, &win.*.title[0], 0xFFFFFFFF, title_color);

    // Close button
    let close_x: i32 = x + cast(i32, w) - 24;
    canvas.fill_rect(cv, close_x, y, 24, 24, 0xFFE81123);
    canvas.draw_text(cv, close_x + 8, y + 8, "X", 0xFFFFFFFF, 0xFFE81123);

    // Window border
    canvas.draw_rect(cv, x, y, w, h + 24, 0xFF404040);

    // Client area background
    canvas.fill_rect(cv, x + 1, y + 24, w - 2, h - 1, win.*.bg_color);

    // Blit window content buffer if it exists
    if win.*.buffer != null {
        let mut wy: u32 = 0;
        while wy < h - 1 && wy + cast(u32, y) + 24 < screen_h {
            let mut wx: u32 = 0;
            while wx < w - 2 && wx + cast(u32, x) + 1 < screen_w {
                let pixel: u32 = (win.*.buffer + cast(usize, wy) * cast(usize, w - 2) + cast(usize, wx)).*;
                if pixel != 0 {
                    canvas.put_pixel(cv, x + 1 + cast(i32, wx), y + 24 + cast(i32, wy), pixel);
                }
                wx = wx + 1;
            }
            wy = wy + 1;
        }
    }
}
