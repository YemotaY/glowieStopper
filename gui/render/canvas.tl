// =============================================================================
// glowieStopper GUI — Canvas (2D Drawing Primitives)
// =============================================================================
// Software rasterizer for drawing shapes, lines, and text onto a surface.
// =============================================================================

module gui.render.canvas;

import gui.fb.framebuffer;
import gui.render.font;
import lib.core.mem;
import lib.core.math;

// A canvas represents a rectangular pixel buffer to draw into
pub struct Canvas {
    buffer:  *mut u32,
    width:   u32,
    height:  u32,
    stride:  u32,   // pixels per row (may differ from width for sub-regions)
}

pub fn from_framebuffer() -> Canvas {
    let fb: *framebuffer.Framebuffer = framebuffer.get();
    return Canvas {
        buffer: fb.*.address,
        width:  fb.*.width,
        height: fb.*.height,
        stride: fb.*.pitch / 4,
    };
}

pub fn from_buffer(buf: *mut u32, w: u32, h: u32) -> Canvas {
    return Canvas { buffer: buf, width: w, height: h, stride: w };
}

pub fn clear(c: *mut Canvas, color: u32) -> void {
    let mut y: u32 = 0;
    while y < c.*.height {
        let row: *mut u32 = c.*.buffer + cast(usize, y) * cast(usize, c.*.stride);
        let mut x: u32 = 0;
        while x < c.*.width {
            (row + cast(usize, x)).* = color;
            x = x + 1;
        }
        y = y + 1;
    }
}

pub fn put_pixel(c: *mut Canvas, x: i32, y: i32, color: u32) -> void {
    if x < 0 || y < 0 || cast(u32, x) >= c.*.width || cast(u32, y) >= c.*.height { return; }
    let off: usize = cast(usize, y) * cast(usize, c.*.stride) + cast(usize, x);
    (c.*.buffer + off).* = color;
}

pub fn fill_rect(c: *mut Canvas, x: i32, y: i32, w: u32, h: u32, color: u32) -> void {
    let x0: i32 = if x < 0 { 0 } else { x };
    let y0: i32 = if y < 0 { 0 } else { y };
    let x1: i32 = math.min_i32(x + cast(i32, w), cast(i32, c.*.width));
    let y1: i32 = math.min_i32(y + cast(i32, h), cast(i32, c.*.height));

    let mut cy: i32 = y0;
    while cy < y1 {
        let row: *mut u32 = c.*.buffer + cast(usize, cy) * cast(usize, c.*.stride);
        let mut cx: i32 = x0;
        while cx < x1 {
            (row + cast(usize, cx)).* = color;
            cx = cx + 1;
        }
        cy = cy + 1;
    }
}

pub fn draw_rect(c: *mut Canvas, x: i32, y: i32, w: u32, h: u32, color: u32) -> void {
    hline(c, x, y, w, color);
    hline(c, x, y + cast(i32, h) - 1, w, color);
    vline(c, x, y, h, color);
    vline(c, x + cast(i32, w) - 1, y, h, color);
}

pub fn hline(c: *mut Canvas, x: i32, y: i32, w: u32, color: u32) -> void {
    fill_rect(c, x, y, w, 1, color);
}

pub fn vline(c: *mut Canvas, x: i32, y: i32, h: u32, color: u32) -> void {
    fill_rect(c, x, y, 1, h, color);
}

// Bresenham line
pub fn draw_line(c: *mut Canvas, x0: i32, y0: i32, x1: i32, y1: i32, color: u32) -> void {
    let mut dx: i32 = math.abs_i32(x1 - x0);
    let mut dy: i32 = -math.abs_i32(y1 - y0);
    let sx: i32 = if x0 < x1 { 1 } else { -1 };
    let sy: i32 = if y0 < y1 { 1 } else { -1 };
    let mut err: i32 = dx + dy;

    let mut cx: i32 = x0;
    let mut cy: i32 = y0;

    while true {
        put_pixel(c, cx, cy, color);
        if cx == x1 && cy == y1 { break; }
        let e2: i32 = 2 * err;
        if e2 >= dy { err = err + dy; cx = cx + sx; }
        if e2 <= dx { err = err + dx; cy = cy + sy; }
    }
}

// Midpoint circle
pub fn draw_circle(c: *mut Canvas, cx: i32, cy: i32, r: i32, color: u32) -> void {
    let mut x: i32 = r;
    let mut y: i32 = 0;
    let mut d: i32 = 1 - r;

    while x >= y {
        put_pixel(c, cx + x, cy + y, color);
        put_pixel(c, cx - x, cy + y, color);
        put_pixel(c, cx + x, cy - y, color);
        put_pixel(c, cx - x, cy - y, color);
        put_pixel(c, cx + y, cy + x, color);
        put_pixel(c, cx - y, cy + x, color);
        put_pixel(c, cx + y, cy - x, color);
        put_pixel(c, cx - y, cy - x, color);
        y = y + 1;
        if d <= 0 {
            d = d + 2 * y + 1;
        } else {
            x = x - 1;
            d = d + 2 * (y - x) + 1;
        }
    }
}

pub fn fill_circle(c: *mut Canvas, cx: i32, cy: i32, r: i32, color: u32) -> void {
    let mut x: i32 = r;
    let mut y: i32 = 0;
    let mut d: i32 = 1 - r;

    while x >= y {
        hline(c, cx - x, cy + y, cast(u32, 2 * x + 1), color);
        hline(c, cx - x, cy - y, cast(u32, 2 * x + 1), color);
        hline(c, cx - y, cy + x, cast(u32, 2 * y + 1), color);
        hline(c, cx - y, cy - x, cast(u32, 2 * y + 1), color);
        y = y + 1;
        if d <= 0 {
            d = d + 2 * y + 1;
        } else {
            x = x - 1;
            d = d + 2 * (y - x) + 1;
        }
    }
}

// Blit another canvas into this one
pub fn blit(dst: *mut Canvas, src: *Canvas, dx: i32, dy: i32) -> void {
    let mut sy: u32 = 0;
    while sy < src.*.height {
        let target_y: i32 = dy + cast(i32, sy);
        if target_y < 0 { sy = sy + 1; continue; }
        if cast(u32, target_y) >= dst.*.height { break; }

        let dst_row: *mut u32 = dst.*.buffer + cast(usize, target_y) * cast(usize, dst.*.stride);
        let src_row: *u32 = src.*.buffer + cast(usize, sy) * cast(usize, src.*.stride);

        let mut sx: u32 = 0;
        while sx < src.*.width {
            let target_x: i32 = dx + cast(i32, sx);
            if target_x >= 0 && cast(u32, target_x) < dst.*.width {
                let pixel: u32 = (src_row + cast(usize, sx)).*;
                if pixel & 0xFF000000 != 0 {  // Simple alpha check (opaque only)
                    (dst_row + cast(usize, target_x)).* = pixel;
                }
            }
            sx = sx + 1;
        }
        sy = sy + 1;
    }
}

// Draw text (8x8 bitmap font)
pub fn draw_text(c: *mut Canvas, x: i32, y: i32, text: *u8, fg: u32, bg: u32) -> void {
    let mut cx: i32 = x;
    let mut i: usize = 0;
    while (text + i).* != 0 {
        let ch: u8 = (text + i).*;
        if ch == '\n' {
            // Handled by caller if needed
        } else {
            font.draw_char(c, cx, y, ch, fg, bg);
            cx = cx + 8;
        }
        i = i + 1;
    }
}
