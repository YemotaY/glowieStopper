// =============================================================================
// glowieStopper GUI — Framebuffer Abstraction
// =============================================================================
// Low-level framebuffer operations. Works with VESA LFB set up by stage2.
// =============================================================================

module gui.fb.framebuffer;

import lib.core.mem;

pub struct Framebuffer {
    address:  *mut u32,   // Linear framebuffer address (32bpp XRGB)
    width:    u32,
    height:   u32,
    pitch:    u32,        // Bytes per scanline
    bpp:      u32,
}

let mut fb: Framebuffer;

pub fn init(addr: *mut u32, w: u32, h: u32, pitch: u32, bpp: u32) -> void {
    fb.address = addr;
    fb.width = w;
    fb.height = h;
    fb.pitch = pitch;
    fb.bpp = bpp;
}

pub fn get() -> *Framebuffer {
    return &fb;
}

pub fn put_pixel(x: u32, y: u32, color: u32) -> void {
    if x >= fb.width || y >= fb.height { return; }
    let offset: usize = cast(usize, y) * cast(usize, fb.pitch / 4) + cast(usize, x);
    (fb.address + offset).* = color;
}

pub fn get_pixel(x: u32, y: u32) -> u32 {
    if x >= fb.width || y >= fb.height { return 0; }
    let offset: usize = cast(usize, y) * cast(usize, fb.pitch / 4) + cast(usize, x);
    return (fb.address + offset).*;
}

pub fn fill_rect(x: u32, y: u32, w: u32, h: u32, color: u32) -> void {
    let x_end: u32 = if x + w > fb.width { fb.width } else { x + w };
    let y_end: u32 = if y + h > fb.height { fb.height } else { y + h };

    let mut cy: u32 = y;
    while cy < y_end {
        let row_offset: usize = cast(usize, cy) * cast(usize, fb.pitch / 4) + cast(usize, x);
        let mut cx: u32 = 0;
        while cx < x_end - x {
            (fb.address + row_offset + cast(usize, cx)).* = color;
            cx = cx + 1;
        }
        cy = cy + 1;
    }
}

pub fn clear(color: u32) -> void {
    fill_rect(0, 0, fb.width, fb.height, color);
}

pub fn blit(dst_x: u32, dst_y: u32, src: *u32, src_w: u32, src_h: u32) -> void {
    let mut sy: u32 = 0;
    while sy < src_h {
        let dy: u32 = dst_y + sy;
        if dy >= fb.height { break; }

        let dst_off: usize = cast(usize, dy) * cast(usize, fb.pitch / 4) + cast(usize, dst_x);
        let src_off: usize = cast(usize, sy) * cast(usize, src_w);
        let count: u32 = if dst_x + src_w > fb.width { fb.width - dst_x } else { src_w };

        mem.copy(cast(*mut u8, fb.address + dst_off),
                 cast(*u8, src + src_off),
                 cast(usize, count) * 4);
        sy = sy + 1;
    }
}

pub fn scroll_up(rows: u32, bg_color: u32) -> void {
    let pixel_rows: usize = cast(usize, rows);
    let row_bytes: usize = cast(usize, fb.pitch);
    let total_rows: usize = cast(usize, fb.height);

    // Move framebuffer up
    mem.move(cast(*mut u8, fb.address),
             cast(*u8, fb.address) + pixel_rows * row_bytes,
             (total_rows - pixel_rows) * row_bytes);

    // Clear bottom
    fill_rect(0, fb.height - rows, fb.width, rows, bg_color);
}

pub fn hline(x: u32, y: u32, w: u32, color: u32) -> void {
    fill_rect(x, y, w, 1, color);
}

pub fn vline(x: u32, y: u32, h: u32, color: u32) -> void {
    fill_rect(x, y, 1, h, color);
}
