// =============================================================================
// glowieStopper GUI — Text Box Widget
// =============================================================================

module gui.widgets.textbox;

import gui.render.canvas;
import gui.render.font;
import gui.event.event;
import lib.core.string;
import lib.core.mem;

pub struct TextBox {
    x:         i32,
    y:         i32,
    width:     u32,
    height:    u32,
    text:      [u8; 256],
    cursor:    usize,
    scroll_x:  usize,
    focused:   bool,
    visible:   bool,
    bg:        u32,
    fg:        u32,
    border:    u32,
}

pub fn create(x: i32, y: i32, w: u32, h: u32) -> TextBox {
    let mut tb: TextBox;
    tb.x = x;
    tb.y = y;
    tb.width = w;
    tb.height = h;
    mem.zero(&mut tb.text[0], 256);
    tb.cursor = 0;
    tb.scroll_x = 0;
    tb.focused = false;
    tb.visible = true;
    tb.bg = 0xFFFFFFFF;
    tb.fg = 0xFF000000;
    tb.border = 0xFF808080;
    return tb;
}

pub fn draw(tb: *TextBox, cv: *mut canvas.Canvas) -> void {
    if !tb.*.visible { return; }

    let border_color: u32 = if tb.*.focused { 0xFF0078D7 } else { tb.*.border };

    canvas.fill_rect(cv, tb.*.x, tb.*.y, tb.*.width, tb.*.height, tb.*.bg);
    canvas.draw_rect(cv, tb.*.x, tb.*.y, tb.*.width, tb.*.height, border_color);

    // Draw text (clipped to box)
    let max_chars: usize = cast(usize, (tb.*.width - 8) / 8);
    let text_len: usize = string.len(&tb.*.text[0]);
    let start: usize = tb.*.scroll_x;
    let end: usize = if start + max_chars < text_len { start + max_chars } else { text_len };

    let mut tx: i32 = tb.*.x + 4;
    let ty: i32 = tb.*.y + cast(i32, (tb.*.height - 8) / 2);

    let mut i: usize = start;
    while i < end {
        let ch: u8 = tb.*.text[i];
        font.draw_char(cv, tx, ty, ch, tb.*.fg, tb.*.bg);
        tx = tx + 8;
        i = i + 1;
    }

    // Draw cursor
    if tb.*.focused {
        let cursor_x: i32 = tb.*.x + 4 + cast(i32, (tb.*.cursor - tb.*.scroll_x) * 8);
        canvas.vline(cv, cursor_x, tb.*.y + 4, tb.*.height - 8, 0xFF000000);
    }
}

pub fn handle_event(tb: *mut TextBox, ev: *event.GUIEvent, parent_x: i32, parent_y: i32) -> bool {
    if ev.*.type == event.EVT_MOUSE_DOWN {
        let mx: i32 = ev.*.mouse.x - parent_x;
        let my: i32 = ev.*.mouse.y - parent_y;
        tb.*.focused = mx >= tb.*.x && mx < tb.*.x + cast(i32, tb.*.width) &&
                       my >= tb.*.y && my < tb.*.y + cast(i32, tb.*.height);
        return tb.*.focused;
    }

    if !tb.*.focused { return false; }

    if ev.*.type == event.EVT_KEY_DOWN {
        let ascii: u8 = ev.*.key.ascii;
        let len: usize = string.len(&tb.*.text[0]);

        // Backspace
        if ev.*.key.scancode == 0x0E {
            if tb.*.cursor > 0 {
                // Shift text left
                let mut i: usize = tb.*.cursor - 1;
                while i < len {
                    tb.*.text[i] = tb.*.text[i + 1];
                    i = i + 1;
                }
                tb.*.cursor = tb.*.cursor - 1;
                ensure_visible(tb);
                return true;
            }
        }
        // Left arrow
        else if ev.*.key.scancode == 0x4B {
            if tb.*.cursor > 0 { tb.*.cursor = tb.*.cursor - 1; ensure_visible(tb); }
            return true;
        }
        // Right arrow
        else if ev.*.key.scancode == 0x4D {
            if tb.*.cursor < len { tb.*.cursor = tb.*.cursor + 1; ensure_visible(tb); }
            return true;
        }
        // Home
        else if ev.*.key.scancode == 0x47 {
            tb.*.cursor = 0; ensure_visible(tb);
            return true;
        }
        // End
        else if ev.*.key.scancode == 0x4F {
            tb.*.cursor = len; ensure_visible(tb);
            return true;
        }
        // Printable
        else if ascii >= 0x20 && ascii < 0x7F && len < 254 {
            // Shift right
            let mut i: usize = len + 1;
            while i > tb.*.cursor {
                tb.*.text[i] = tb.*.text[i - 1];
                i = i - 1;
            }
            tb.*.text[tb.*.cursor] = ascii;
            tb.*.cursor = tb.*.cursor + 1;
            ensure_visible(tb);
            return true;
        }
    }

    return false;
}

fn ensure_visible(tb: *mut TextBox) -> void {
    let max_vis: usize = cast(usize, (tb.*.width - 8) / 8);
    if tb.*.cursor < tb.*.scroll_x {
        tb.*.scroll_x = tb.*.cursor;
    }
    if tb.*.cursor >= tb.*.scroll_x + max_vis {
        tb.*.scroll_x = tb.*.cursor - max_vis + 1;
    }
}

pub fn get_text(tb: *TextBox) -> *u8 {
    return &tb.*.text[0];
}

pub fn set_text(tb: *mut TextBox, text: *u8) -> void {
    string.copy_n(&mut tb.*.text[0], text, 255);
    tb.*.cursor = string.len(&tb.*.text[0]);
    tb.*.scroll_x = 0;
}
