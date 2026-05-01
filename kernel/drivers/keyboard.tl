// =============================================================================
// glowieStopper Kernel — PS/2 Keyboard Driver
// =============================================================================
// Handles scan codes from the PS/2 keyboard controller (port 0x60).
// Converts scan codes to key events and maintains modifier state.
// =============================================================================

module kernel.drivers.keyboard;

import kernel.drivers.pic;
import kernel.drivers.serial;

// =============================================================================
// PS/2 Ports
// =============================================================================
const KBD_DATA:   u16 = 0x60;
const KBD_STATUS: u16 = 0x64;
const KBD_CMD:    u16 = 0x64;

fn outb(port: u16, value: u8) -> void {
    asm { "out dx, al" : : "d"(port), "a"(value) : }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm { "in al, dx" : "=a"(result) : "d"(port) : }
    return result;
}

// =============================================================================
// Key Event
// =============================================================================
pub struct KeyEvent {
    scancode:  u8,
    keycode:   u8,     // ASCII or special key code
    pressed:   bool,   // true = key down, false = key up
    shift:     bool,
    ctrl:      bool,
    alt:       bool,
}

// Special key codes (non-ASCII)
pub const KEY_ESCAPE:    u8 = 0x80;
pub const KEY_F1:        u8 = 0x81;
pub const KEY_F2:        u8 = 0x82;
pub const KEY_F3:        u8 = 0x83;
pub const KEY_F4:        u8 = 0x84;
pub const KEY_F5:        u8 = 0x85;
pub const KEY_F6:        u8 = 0x86;
pub const KEY_F7:        u8 = 0x87;
pub const KEY_F8:        u8 = 0x88;
pub const KEY_F9:        u8 = 0x89;
pub const KEY_F10:       u8 = 0x8A;
pub const KEY_F11:       u8 = 0x8B;
pub const KEY_F12:       u8 = 0x8C;
pub const KEY_UP:        u8 = 0x90;
pub const KEY_DOWN:      u8 = 0x91;
pub const KEY_LEFT:      u8 = 0x92;
pub const KEY_RIGHT:     u8 = 0x93;
pub const KEY_HOME:      u8 = 0x94;
pub const KEY_END:       u8 = 0x95;
pub const KEY_PAGEUP:    u8 = 0x96;
pub const KEY_PAGEDOWN:  u8 = 0x97;
pub const KEY_INSERT:    u8 = 0x98;
pub const KEY_DELETE:    u8 = 0x99;
pub const KEY_BACKSPACE: u8 = 0x08;
pub const KEY_TAB:       u8 = 0x09;
pub const KEY_ENTER:     u8 = 0x0A;

// =============================================================================
// State
// =============================================================================
let mut shift_held: bool = false;
let mut ctrl_held:  bool = false;
let mut alt_held:   bool = false;
let mut caps_lock:  bool = false;

// Keyboard buffer (ring buffer)
const BUFFER_SIZE: usize = 256;
let mut buffer: [KeyEvent; 256];
let mut buf_read:  usize = 0;
let mut buf_write: usize = 0;
let mut buf_count: usize = 0;

// Scan code to ASCII translation table (US QWERTY, set 1)
const SCANCODE_TO_ASCII: [u8; 128] = [
    0, 0x1B, '1', '2', '3', '4', '5', '6', '7', '8', '9', '0', '-', '=', 0x08,
    0x09, 'q', 'w', 'e', 'r', 't', 'y', 'u', 'i', 'o', 'p', '[', ']', 0x0A,
    0, 'a', 's', 'd', 'f', 'g', 'h', 'j', 'k', 'l', ';', 0x27, '`',
    0, '\\', 'z', 'x', 'c', 'v', 'b', 'n', 'm', ',', '.', '/', 0,
    '*', 0, ' ', 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,    // F1-F10
    0, 0,                               // Num Lock, Scroll Lock
    0, 0, 0, '-', 0, 0, 0, '+', 0, 0, 0, 0, 0,  // Numpad
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // Extended
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, // More
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

const SCANCODE_TO_ASCII_SHIFT: [u8; 128] = [
    0, 0x1B, '!', '@', '#', '$', '%', '^', '&', '*', '(', ')', '_', '+', 0x08,
    0x09, 'Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', '{', '}', 0x0A,
    0, 'A', 'S', 'D', 'F', 'G', 'H', 'J', 'K', 'L', ':', '"', '~',
    0, '|', 'Z', 'X', 'C', 'V', 'B', 'N', 'M', '<', '>', '?', 0,
    '*', 0, ' ', 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0,
    0, 0, 0, '-', 0, 0, 0, '+', 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Clear buffer
    buf_read = 0;
    buf_write = 0;
    buf_count = 0;

    // Flush keyboard buffer
    while (inb(KBD_STATUS) & 0x01) != 0 {
        inb(KBD_DATA);
    }

    // Unmask IRQ1 (keyboard)
    pic.unmask(1);
}

// =============================================================================
// IRQ Handler
// =============================================================================
pub fn handle_irq() -> void {
    let scancode: u8 = inb(KBD_DATA);

    let pressed: bool = (scancode & 0x80) == 0;
    let code: u8 = scancode & 0x7F;

    // Handle modifier keys
    switch code {
        case 0x2A: { shift_held = pressed; return; }  // Left Shift
        case 0x36: { shift_held = pressed; return; }  // Right Shift
        case 0x1D: { ctrl_held = pressed; return; }   // Ctrl
        case 0x38: { alt_held = pressed; return; }     // Alt
        case 0x3A: {
            if pressed { caps_lock = !caps_lock; }
            return;
        }
        default: {}
    }

    // Translate scancode to ASCII
    let mut ascii: u8;
    if shift_held {
        ascii = SCANCODE_TO_ASCII_SHIFT[cast(usize, code)];
    } else {
        ascii = SCANCODE_TO_ASCII[cast(usize, code)];
    }

    // Caps lock for letters
    if caps_lock && ascii >= 'a' && ascii <= 'z' {
        ascii = ascii - 32;
    } else if caps_lock && ascii >= 'A' && ascii <= 'Z' {
        ascii = ascii + 32;
    }

    // Create key event
    let event: KeyEvent;
    event.scancode = code;
    event.keycode  = ascii;
    event.pressed  = pressed;
    event.shift    = shift_held;
    event.ctrl     = ctrl_held;
    event.alt      = alt_held;

    // Add to buffer
    if buf_count < BUFFER_SIZE {
        buffer[buf_write] = event;
        buf_write = (buf_write + 1) % BUFFER_SIZE;
        buf_count = buf_count + 1;
    }
}

// =============================================================================
// Public Interface
// =============================================================================

/// Get next key event (blocking)
pub fn read_event() -> KeyEvent {
    while buf_count == 0 {
        asm { "hlt" : : : }
    }

    let event: KeyEvent = buffer[buf_read];
    buf_read = (buf_read + 1) % BUFFER_SIZE;
    buf_count = buf_count - 1;
    return event;
}

/// Check if there's a key event available
pub fn has_event() -> bool {
    return buf_count > 0;
}

/// Read a character (blocking, returns ASCII)
pub fn read_char() -> u8 {
    while true {
        let event: KeyEvent = read_event();
        if event.pressed && event.keycode != 0 {
            return event.keycode;
        }
    }
    return 0; // Unreachable
}
