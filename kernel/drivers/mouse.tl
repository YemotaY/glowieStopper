// =============================================================================
// glowieStopper Kernel — PS/2 Mouse Driver
// =============================================================================

module kernel.drivers.mouse;

import kernel.drivers.pic;

const MOUSE_DATA:   u16 = 0x60;
const MOUSE_STATUS: u16 = 0x64;
const MOUSE_CMD:    u16 = 0x64;

fn outb(port: u16, value: u8) -> void {
    asm { "out dx, al" : : "d"(port), "a"(value) : }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm { "in al, dx" : "=a"(result) : "d"(port) : }
    return result;
}

// =============================================================================
// Mouse Event
// =============================================================================
pub struct MouseEvent {
    dx:          i16,    // X movement delta
    dy:          i16,    // Y movement delta
    left:        bool,
    right:       bool,
    middle:      bool,
}

// State
let mut mouse_cycle: u8 = 0;
let mut mouse_bytes: [u8; 3];

pub let mut mouse_x: i32 = 0;
pub let mut mouse_y: i32 = 0;

const EVENT_BUFFER_SIZE: usize = 64;
let mut event_buffer: [MouseEvent; 64];
let mut ev_read:  usize = 0;
let mut ev_write: usize = 0;
let mut ev_count: usize = 0;

// =============================================================================
// Initialization
// =============================================================================
fn wait_write() -> void {
    let mut timeout: u32 = 100000;
    while timeout > 0 {
        if (inb(MOUSE_STATUS) & 0x02) == 0 { return; }
        timeout = timeout - 1;
    }
}

fn wait_read() -> void {
    let mut timeout: u32 = 100000;
    while timeout > 0 {
        if (inb(MOUSE_STATUS) & 0x01) != 0 { return; }
        timeout = timeout - 1;
    }
}

fn mouse_write(byte: u8) -> void {
    wait_write();
    outb(MOUSE_CMD, 0xD4);   // Tell controller to forward to mouse
    wait_write();
    outb(MOUSE_DATA, byte);
}

fn mouse_read() -> u8 {
    wait_read();
    return inb(MOUSE_DATA);
}

pub fn init() -> void {
    mouse_cycle = 0;
    mouse_x = 512;   // Center of 1024 screen
    mouse_y = 384;   // Center of 768 screen

    // Enable auxiliary device (mouse)
    wait_write();
    outb(MOUSE_CMD, 0xA8);

    // Enable interrupts
    wait_write();
    outb(MOUSE_CMD, 0x20);   // Get Compaq Status byte
    wait_read();
    let status: u8 = inb(MOUSE_DATA);
    let new_status: u8 = status | 0x02;  // Enable IRQ12
    wait_write();
    outb(MOUSE_CMD, 0x60);   // Set Compaq Status byte
    wait_write();
    outb(MOUSE_DATA, new_status);

    // Set defaults
    mouse_write(0xF6);
    mouse_read();  // ACK

    // Enable data reporting
    mouse_write(0xF4);
    mouse_read();  // ACK

    // Unmask IRQ12
    pic.unmask(12);
}

// =============================================================================
// IRQ Handler
// =============================================================================
pub fn handle_irq() -> void {
    let byte: u8 = inb(MOUSE_DATA);

    switch mouse_cycle {
        case 0: {
            // First byte: buttons + sign bits + overflow
            if (byte & 0x08) != 0 {  // Bit 3 always set
                mouse_bytes[0] = byte;
                mouse_cycle = 1;
            }
        }
        case 1: {
            mouse_bytes[1] = byte;   // X movement
            mouse_cycle = 2;
        }
        case 2: {
            mouse_bytes[2] = byte;   // Y movement
            mouse_cycle = 0;

            // Process complete packet
            process_packet();
        }
        default: {
            mouse_cycle = 0;
        }
    }
}

fn process_packet() -> void {
    // Decode movement (sign-extend if negative)
    let mut dx: i16 = cast(i16, mouse_bytes[1]);
    let mut dy: i16 = cast(i16, mouse_bytes[2]);

    if (mouse_bytes[0] & 0x10) != 0 {
        dx = dx | cast(i16, 0xFF00);  // Sign extend X
    }
    if (mouse_bytes[0] & 0x20) != 0 {
        dy = dy | cast(i16, 0xFF00);  // Sign extend Y
    }

    // Discard overflow packets
    if (mouse_bytes[0] & 0xC0) != 0 {
        return;
    }

    // Update absolute position
    mouse_x = mouse_x + cast(i32, dx);
    mouse_y = mouse_y - cast(i32, dy);  // Y is inverted

    // Clamp to screen bounds
    if mouse_x < 0 { mouse_x = 0; }
    if mouse_y < 0 { mouse_y = 0; }
    if mouse_x > 1023 { mouse_x = 1023; }
    if mouse_y > 767 { mouse_y = 767; }

    // Create event
    let event: MouseEvent;
    event.dx     = dx;
    event.dy     = dy;
    event.left   = (mouse_bytes[0] & 0x01) != 0;
    event.right  = (mouse_bytes[0] & 0x02) != 0;
    event.middle = (mouse_bytes[0] & 0x04) != 0;

    // Buffer event
    if ev_count < EVENT_BUFFER_SIZE {
        event_buffer[ev_write] = event;
        ev_write = (ev_write + 1) % EVENT_BUFFER_SIZE;
        ev_count = ev_count + 1;
    }
}

// =============================================================================
// Public Interface
// =============================================================================

pub fn has_event() -> bool {
    return ev_count > 0;
}

pub fn read_event() -> MouseEvent {
    while ev_count == 0 {
        asm { "hlt" : : : }
    }
    let event: MouseEvent = event_buffer[ev_read];
    ev_read = (ev_read + 1) % EVENT_BUFFER_SIZE;
    ev_count = ev_count - 1;
    return event;
}

pub fn get_position() -> (i32, i32) {
    return (mouse_x, mouse_y);
}
