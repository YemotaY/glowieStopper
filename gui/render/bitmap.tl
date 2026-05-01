// =============================================================================
// glowieStopper GUI — Bitmap Image
// =============================================================================
// Simple uncompressed 32-bit XRGB bitmap for icons, cursors, and sprites.
// =============================================================================

module gui.render.bitmap;

import lib.core.mem;
import lib.core.types;

pub struct Bitmap {
    width:   u32,
    height:  u32,
    pixels:  *mut u32,
}

// tBMP format: simple header + raw pixel data
// Magic: "TBMP" (4 bytes)
// Width: u32
// Height: u32
// Pixels: width * height * u32 (top-to-bottom, left-to-right, XRGB)
pub fn load_tbmp(data: *u8, len: usize, bmp: *mut Bitmap) -> bool {
    if len < 12 { return false; }

    if (data + 0).* != 'T' || (data + 1).* != 'B' ||
       (data + 2).* != 'M' || (data + 3).* != 'P' {
        return false;
    }

    bmp.*.width = cast(u32, (data + 4).*) |
                  (cast(u32, (data + 5).*) << 8) |
                  (cast(u32, (data + 6).*) << 16) |
                  (cast(u32, (data + 7).*) << 24);

    bmp.*.height = cast(u32, (data + 8).*) |
                   (cast(u32, (data + 9).*) << 8) |
                   (cast(u32, (data + 10).*) << 16) |
                   (cast(u32, (data + 11).*) << 24);

    let pixel_bytes: usize = cast(usize, bmp.*.width) * cast(usize, bmp.*.height) * 4;
    if len < 12 + pixel_bytes { return false; }

    bmp.*.pixels = cast(*mut u32, data + 12);
    return true;
}

pub fn get_pixel(bmp: *Bitmap, x: u32, y: u32) -> u32 {
    if x >= bmp.*.width || y >= bmp.*.height { return 0; }
    let off: usize = cast(usize, y) * cast(usize, bmp.*.width) + cast(usize, x);
    return (bmp.*.pixels + off).*;
}

// =============================================================================
// Built-in Cursor (12x19 arrow)
// =============================================================================
const CURSOR_W: u32 = 12;
const CURSOR_H: u32 = 19;

// Binary cursor sprite (1=white, 2=black, 0=transparent)
let cursor_data: [u8; 228] = [
    1,0,0,0,0,0,0,0,0,0,0,0,
    1,1,0,0,0,0,0,0,0,0,0,0,
    1,2,1,0,0,0,0,0,0,0,0,0,
    1,2,2,1,0,0,0,0,0,0,0,0,
    1,2,2,2,1,0,0,0,0,0,0,0,
    1,2,2,2,2,1,0,0,0,0,0,0,
    1,2,2,2,2,2,1,0,0,0,0,0,
    1,2,2,2,2,2,2,1,0,0,0,0,
    1,2,2,2,2,2,2,2,1,0,0,0,
    1,2,2,2,2,2,2,2,2,1,0,0,
    1,2,2,2,2,2,2,2,2,2,1,0,
    1,2,2,2,2,2,1,1,1,1,1,0,
    1,2,2,2,1,2,1,0,0,0,0,0,
    1,2,2,1,0,1,2,1,0,0,0,0,
    1,2,1,0,0,1,2,1,0,0,0,0,
    1,1,0,0,0,0,1,2,1,0,0,0,
    1,0,0,0,0,0,1,2,1,0,0,0,
    0,0,0,0,0,0,0,1,1,0,0,0,
    0,0,0,0,0,0,0,0,0,0,0,0,
];

pub fn draw_cursor(c: *mut canvas.Canvas, x: i32, y: i32) -> void {
    let mut py: u32 = 0;
    while py < CURSOR_H {
        let mut px: u32 = 0;
        while px < CURSOR_W {
            let v: u8 = cursor_data[cast(usize, py) * cast(usize, CURSOR_W) + cast(usize, px)];
            if v == 1 {
                canvas.put_pixel(c, x + cast(i32, px), y + cast(i32, py), 0xFFFFFFFF);
            } else if v == 2 {
                canvas.put_pixel(c, x + cast(i32, px), y + cast(i32, py), 0xFF000000);
            }
            px = px + 1;
        }
        py = py + 1;
    }
}

import gui.render.canvas;

pub fn get_cursor_width() -> u32 { return CURSOR_W; }
pub fn get_cursor_height() -> u32 { return CURSOR_H; }
