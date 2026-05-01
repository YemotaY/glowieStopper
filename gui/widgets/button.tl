// =============================================================================
// glowieStopper GUI — Button Widget
// =============================================================================

module gui.widgets.button;

import gui.render.canvas;
import gui.render.font;
import gui.event.event;
import lib.core.string;

pub struct Button {
    x:        i32,
    y:        i32,
    width:    u32,
    height:   u32,
    label:    [u8; 32],
    bg:       u32,
    fg:       u32,
    hover_bg: u32,
    pressed:  bool,
    hovered:  bool,
    visible:  bool,
}

pub fn create(x: i32, y: i32, w: u32, h: u32, label: *u8) -> Button {
    let mut btn: Button;
    btn.x = x;
    btn.y = y;
    btn.width = w;
    btn.height = h;
    string.copy_n(&mut btn.label[0], label, 31);
    btn.bg = 0xFFE0E0E0;
    btn.fg = 0xFF000000;
    btn.hover_bg = 0xFFCCCCCC;
    btn.pressed = false;
    btn.hovered = false;
    btn.visible = true;
    return btn;
}

pub fn draw(btn: *Button, cv: *mut canvas.Canvas) -> void {
    if !btn.*.visible { return; }

    let bg: u32 = if btn.*.pressed { 0xFFB0B0B0 }
                  else if btn.*.hovered { btn.*.hover_bg }
                  else { btn.*.bg };

    canvas.fill_rect(cv, btn.*.x, btn.*.y, btn.*.width, btn.*.height, bg);
    canvas.draw_rect(cv, btn.*.x, btn.*.y, btn.*.width, btn.*.height, 0xFF808080);

    // Center text
    let text_w: u32 = font.text_width(&btn.*.label[0]);
    let tx: i32 = btn.*.x + cast(i32, (btn.*.width - text_w) / 2);
    let ty: i32 = btn.*.y + cast(i32, (btn.*.height - 8) / 2);
    canvas.draw_text(cv, tx, ty, &btn.*.label[0], btn.*.fg, bg);
}

pub fn handle_event(btn: *mut Button, ev: *event.GUIEvent, parent_x: i32, parent_y: i32) -> bool {
    let mx: i32 = ev.*.mouse.x - parent_x;
    let my: i32 = ev.*.mouse.y - parent_y;

    let inside: bool = mx >= btn.*.x && mx < btn.*.x + cast(i32, btn.*.width) &&
                       my >= btn.*.y && my < btn.*.y + cast(i32, btn.*.height);

    switch ev.*.type {
        case event.EVT_MOUSE_MOVE: {
            btn.*.hovered = inside;
        }
        case event.EVT_MOUSE_DOWN: {
            if inside {
                btn.*.pressed = true;
                return true;
            }
        }
        case event.EVT_MOUSE_UP: {
            if btn.*.pressed && inside {
                btn.*.pressed = false;
                return true;  // Click!
            }
            btn.*.pressed = false;
        }
    }

    return false;
}
