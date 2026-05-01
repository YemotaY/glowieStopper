// =============================================================================
// glowieStopper GUI — Event System
// =============================================================================

module gui.event.event;

// =============================================================================
// Event Types
// =============================================================================
pub const EVT_NONE:        u8 = 0;
pub const EVT_KEY_DOWN:    u8 = 1;
pub const EVT_KEY_UP:      u8 = 2;
pub const EVT_MOUSE_DOWN:  u8 = 3;
pub const EVT_MOUSE_UP:    u8 = 4;
pub const EVT_MOUSE_MOVE:  u8 = 5;
pub const EVT_MOUSE_SCROLL:u8 = 6;
pub const EVT_FOCUS:       u8 = 7;
pub const EVT_BLUR:        u8 = 8;
pub const EVT_CLOSE:       u8 = 9;
pub const EVT_RESIZE:      u8 = 10;
pub const EVT_PAINT:       u8 = 11;

// =============================================================================
// Event Data
// =============================================================================
pub struct KeyEventData {
    scancode:  u8,
    ascii:     u8,
    modifiers: u8,    // bit 0=shift, 1=ctrl, 2=alt
}

pub struct MouseEventData {
    x:        i32,
    y:        i32,
    button:   u8,
    scroll:   i8,
}

pub struct ResizeEventData {
    width:    u32,
    height:   u32,
}

pub struct GUIEvent {
    type:     u8,
    // Union-like fields — only one is valid depending on type
    key:      KeyEventData,
    mouse:    MouseEventData,
    resize:   ResizeEventData,
}

pub fn make_key_event(type: u8, scancode: u8, ascii: u8, mods: u8) -> GUIEvent {
    let mut ev: GUIEvent;
    ev.type = type;
    ev.key.scancode = scancode;
    ev.key.ascii = ascii;
    ev.key.modifiers = mods;
    return ev;
}

pub fn make_mouse_event(type: u8, x: i32, y: i32, btn: u8) -> GUIEvent {
    let mut ev: GUIEvent;
    ev.type = type;
    ev.mouse.x = x;
    ev.mouse.y = y;
    ev.mouse.button = btn;
    ev.mouse.scroll = 0;
    return ev;
}

pub fn is_key_event(ev: *GUIEvent) -> bool {
    return ev.*.type == EVT_KEY_DOWN || ev.*.type == EVT_KEY_UP;
}

pub fn is_mouse_event(ev: *GUIEvent) -> bool {
    return ev.*.type == EVT_MOUSE_DOWN || ev.*.type == EVT_MOUSE_UP ||
           ev.*.type == EVT_MOUSE_MOVE || ev.*.type == EVT_MOUSE_SCROLL;
}
