// =============================================================================
// glowieStopper Kernel — VGA / Framebuffer Driver
// =============================================================================
// Dual-mode display: VGA text mode (0xB8000) for early boot console,
// and linear framebuffer (set by Stage 2 VESA) for GUI.
// =============================================================================

module kernel.drivers.vga;

import kernel.drivers.serial;
import lib.core.mem;

// =============================================================================
// VGA Text Mode (80x25, 16 colors)
// =============================================================================
const TEXT_BUFFER: u64 = 0xB8000;
const TEXT_COLS:   u32 = 80;
const TEXT_ROWS:   u32 = 25;

let mut cursor_x: u32 = 0;
let mut cursor_y: u32 = 0;
let mut text_color: u8 = 0x0F;  // White on black

pub fn set_color(fg: u8, bg: u8) -> void {
    text_color = (bg << 4) | (fg & 0x0F);
}

pub fn clear() -> void {
    let buf: *mut u16 = cast(*mut u16, TEXT_BUFFER);
    let blank: u16 = (cast(u16, text_color) << 8) | 0x20;  // Space with color

    for i in 0..(TEXT_COLS * TEXT_ROWS) {
        (buf + i).* = blank;
    }

    cursor_x = 0;
    cursor_y = 0;
    update_cursor();
}

pub fn put_char(c: u8) -> void {
    if c == 0x0A {
        // Newline
        cursor_x = 0;
        cursor_y = cursor_y + 1;
    } else if c == 0x0D {
        // Carriage return
        cursor_x = 0;
    } else if c == 0x08 {
        // Backspace
        if cursor_x > 0 {
            cursor_x = cursor_x - 1;
            put_char_at(cursor_x, cursor_y, ' ', text_color);
        }
    } else if c == 0x09 {
        // Tab — align to 8-column boundary
        cursor_x = (cursor_x + 8) & ~7;
    } else {
        put_char_at(cursor_x, cursor_y, c, text_color);
        cursor_x = cursor_x + 1;
    }

    // Wrap
    if cursor_x >= TEXT_COLS {
        cursor_x = 0;
        cursor_y = cursor_y + 1;
    }

    // Scroll
    if cursor_y >= TEXT_ROWS {
        scroll_up();
        cursor_y = TEXT_ROWS - 1;
    }

    update_cursor();
}

pub fn print(s: *u8) -> void {
    let mut i: usize = 0;
    while (s + i).* != 0 {
        put_char((s + i).*);
        i = i + 1;
    }
}

pub fn println(s: *u8) -> void {
    print(s);
    put_char(0x0A);
}

pub fn print_hex(value: u64) -> void {
    let hex_chars: *u8 = "0123456789ABCDEF";
    print("0x");

    let mut started: bool = false;
    for i in 0..16 {
        let shift: u32 = cast(u32, (15 - i) * 4);
        let nibble: u8 = cast(u8, (value >> shift) & 0x0F);
        if nibble != 0 || started || i == 15 {
            put_char((hex_chars + cast(usize, nibble)).*);
            started = true;
        }
    }
}

pub fn print_dec(value: u64) -> void {
    if value == 0 {
        put_char('0');
        return;
    }

    let mut buf: [u8; 20];
    let mut i: usize = 0;
    let mut v: u64 = value;

    while v > 0 {
        buf[i] = cast(u8, (v % 10)) + '0';
        v = v / 10;
        i = i + 1;
    }

    // Print in reverse
    while i > 0 {
        i = i - 1;
        put_char(buf[i]);
    }
}

fn put_char_at(x: u32, y: u32, c: u8, color: u8) -> void {
    let offset: usize = cast(usize, y * TEXT_COLS + x);
    let buf: *mut u16 = cast(*mut u16, TEXT_BUFFER);
    (buf + offset).* = (cast(u16, color) << 8) | cast(u16, c);
}

fn scroll_up() -> void {
    let buf: *mut u16 = cast(*mut u16, TEXT_BUFFER);

    // Move all rows up by one
    for row in 1..TEXT_ROWS {
        let dst_off: usize = cast(usize, (row - 1) * TEXT_COLS);
        let src_off: usize = cast(usize, row * TEXT_COLS);
        for col in 0..TEXT_COLS {
            (buf + dst_off + cast(usize, col)).* = (buf + src_off + cast(usize, col)).*;
        }
    }

    // Clear last row
    let blank: u16 = (cast(u16, text_color) << 8) | 0x20;
    let last_off: usize = cast(usize, (TEXT_ROWS - 1) * TEXT_COLS);
    for col in 0..TEXT_COLS {
        (buf + last_off + cast(usize, col)).* = blank;
    }
}

fn update_cursor() -> void {
    let pos: u16 = cast(u16, cursor_y * TEXT_COLS + cursor_x);

    // VGA cursor via CRTC registers (port 0x3D4/0x3D5)
    asm volatile {
        "mov dx, 0x3D4"
        "mov al, 0x0F"
        "out dx, al"
        "mov dx, 0x3D5"
        "mov al, %0"
        "out dx, al"
        "mov dx, 0x3D4"
        "mov al, 0x0E"
        "out dx, al"
        "mov dx, 0x3D5"
        "mov al, %1"
        "out dx, al"
        : // no outputs
        : "r"(cast(u8, pos & 0xFF)), "r"(cast(u8, (pos >> 8) & 0xFF))
        : "dx", "ax"
    }
}

// =============================================================================
// Linear Framebuffer (VESA)
// =============================================================================
// Framebuffer info is passed by the bootloader in BootInfo at 0x90000.

pub struct FramebufferInfo {
    address:     u64,
    width:       u32,
    height:      u32,
    pitch:       u32,       // Bytes per row
    bpp:         u32,       // Bits per pixel (32)
    enabled:     bool,
}

let mut fb: FramebufferInfo;

pub fn fb_init(addr: u64, width: u32, height: u32, bpp: u32) -> void {
    fb.address = addr;
    fb.width   = width;
    fb.height  = height;
    fb.bpp     = bpp;
    fb.pitch   = width * (bpp / 8);
    fb.enabled = true;

    serial.print("    Framebuffer: ");
    serial.print_dec(cast(u64, width));
    serial.print("x");
    serial.print_dec(cast(u64, height));
    serial.print("x");
    serial.print_dec(cast(u64, bpp));
    serial.print(" @ ");
    serial.print_hex(addr);
    serial.println("");
}

pub fn fb_get_info() -> *FramebufferInfo {
    return &fb;
}

// Set pixel at (x, y) to ARGB color
pub fn fb_put_pixel(x: u32, y: u32, color: u32) -> void {
    if !fb.enabled || x >= fb.width || y >= fb.height {
        return;
    }

    let offset: u64 = cast(u64, y) * cast(u64, fb.pitch) + cast(u64, x) * 4;
    let pixel: *mut u32 = cast(*mut u32, fb.address + offset);
    pixel.* = color;
}

// Get pixel at (x, y)
pub fn fb_get_pixel(x: u32, y: u32) -> u32 {
    if !fb.enabled || x >= fb.width || y >= fb.height {
        return 0;
    }

    let offset: u64 = cast(u64, y) * cast(u64, fb.pitch) + cast(u64, x) * 4;
    let pixel: *u32 = cast(*u32, fb.address + offset);
    return pixel.*;
}

// Fill rectangle with solid color
pub fn fb_fill_rect(x: u32, y: u32, w: u32, h: u32, color: u32) -> void {
    if !fb.enabled {
        return;
    }

    let x1: u32 = if x >= fb.width { fb.width } else { x };
    let y1: u32 = if y >= fb.height { fb.height } else { y };
    let x2: u32 = if x + w > fb.width { fb.width } else { x + w };
    let y2: u32 = if y + h > fb.height { fb.height } else { y + h };

    for row in y1..y2 {
        let row_addr: u64 = fb.address + cast(u64, row) * cast(u64, fb.pitch)
                            + cast(u64, x1) * 4;
        let pixel: *mut u32 = cast(*mut u32, row_addr);
        for col in 0..(x2 - x1) {
            (pixel + cast(usize, col)).* = color;
        }
    }
}

// Draw horizontal line
pub fn fb_hline(x: u32, y: u32, w: u32, color: u32) -> void {
    fb_fill_rect(x, y, w, 1, color);
}

// Draw vertical line
pub fn fb_vline(x: u32, y: u32, h: u32, color: u32) -> void {
    fb_fill_rect(x, y, 1, h, color);
}

// Draw rectangle outline
pub fn fb_draw_rect(x: u32, y: u32, w: u32, h: u32, color: u32) -> void {
    fb_hline(x, y, w, color);
    fb_hline(x, y + h - 1, w, color);
    fb_vline(x, y, h, color);
    fb_vline(x + w - 1, y, h, color);
}

// Blit raw pixel data (ARGB, row-major) to framebuffer
pub fn fb_blit(x: u32, y: u32, w: u32, h: u32, data: *u32) -> void {
    if !fb.enabled {
        return;
    }

    for row in 0..h {
        if y + row >= fb.height { break; }

        let dst_addr: u64 = fb.address + cast(u64, y + row) * cast(u64, fb.pitch)
                            + cast(u64, x) * 4;
        let dst: *mut u32 = cast(*mut u32, dst_addr);
        let src: *u32 = data + cast(usize, row * w);

        let cols: u32 = if x + w > fb.width { fb.width - x } else { w };
        for col in 0..cols {
            (dst + cast(usize, col)).* = (src + cast(usize, col)).*;
        }
    }
}

// Clear entire screen to color
pub fn fb_clear(color: u32) -> void {
    fb_fill_rect(0, 0, fb.width, fb.height, color);
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Set default text mode colors
    text_color = 0x0F;
    clear();
    println("glowieStopper v0.1.0");
    serial.println("    VGA text mode initialized.");
}
