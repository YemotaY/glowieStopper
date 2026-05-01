// =============================================================================
// glowieStopper GUI — Panel Widget
// =============================================================================

module gui.widgets.panel;

import gui.render.canvas;

pub struct Panel {
    x:       i32,
    y:       i32,
    width:   u32,
    height:  u32,
    bg:      u32,
    border:  u32,
    visible: bool,
}

pub fn create(x: i32, y: i32, w: u32, h: u32, bg: u32) -> Panel {
    let mut p: Panel;
    p.x = x;
    p.y = y;
    p.width = w;
    p.height = h;
    p.bg = bg;
    p.border = 0xFF808080;
    p.visible = true;
    return p;
}

pub fn draw(p: *Panel, cv: *mut canvas.Canvas) -> void {
    if !p.*.visible { return; }
    canvas.fill_rect(cv, p.*.x, p.*.y, p.*.width, p.*.height, p.*.bg);
    canvas.draw_rect(cv, p.*.x, p.*.y, p.*.width, p.*.height, p.*.border);
}
