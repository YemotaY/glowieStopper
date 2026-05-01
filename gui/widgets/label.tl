// =============================================================================
// glowieStopper GUI — Label Widget
// =============================================================================

module gui.widgets.label;

import gui.render.canvas;
import gui.render.font;
import lib.core.string;

pub struct Label {
    x:       i32,
    y:       i32,
    text:    [u8; 128],
    fg:      u32,
    visible: bool,
}

pub fn create(x: i32, y: i32, text: *u8, fg: u32) -> Label {
    let mut lbl: Label;
    lbl.x = x;
    lbl.y = y;
    string.copy_n(&mut lbl.text[0], text, 127);
    lbl.fg = fg;
    lbl.visible = true;
    return lbl;
}

pub fn draw(lbl: *Label, cv: *mut canvas.Canvas, bg: u32) -> void {
    if !lbl.*.visible { return; }
    canvas.draw_text(cv, lbl.*.x, lbl.*.y, &lbl.*.text[0], lbl.*.fg, bg);
}

pub fn set_text(lbl: *mut Label, text: *u8) -> void {
    string.copy_n(&mut lbl.*.text[0], text, 127);
}
