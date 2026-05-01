// =============================================================================
// glowieStopper Kernel — Serial Port Driver (COM1)
// =============================================================================
// Used for debug output. Talks to 16550 UART at I/O port 0x3F8.
// =============================================================================

module kernel.drivers.serial;

// =============================================================================
// COM1 Port Constants
// =============================================================================
const COM1: u16 = 0x3F8;
const COM1_DATA:       u16 = 0x3F8;   // Data register (R/W)
const COM1_INT_ENABLE: u16 = 0x3F9;   // Interrupt enable
const COM1_FIFO:       u16 = 0x3FA;   // FIFO control
const COM1_LINE_CTRL:  u16 = 0x3FB;   // Line control
const COM1_MODEM_CTRL: u16 = 0x3FC;   // Modem control
const COM1_LINE_STAT:  u16 = 0x3FD;   // Line status
const COM1_MODEM_STAT: u16 = 0x3FE;   // Modem status

// =============================================================================
// I/O Helpers
// =============================================================================
fn outb(port: u16, value: u8) -> void {
    asm {
        "out dx, al"
        :
        : "d"(port), "a"(value)
        :
    }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm {
        "in al, dx"
        : "=a"(result)
        : "d"(port)
        :
    }
    return result;
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    outb(COM1_INT_ENABLE, 0x00);  // Disable interrupts
    outb(COM1_LINE_CTRL,  0x80);  // Enable DLAB (divisor latch)
    outb(COM1_DATA,       0x03);  // Divisor low byte (38400 baud)
    outb(COM1_INT_ENABLE, 0x00);  // Divisor high byte
    outb(COM1_LINE_CTRL,  0x03);  // 8 bits, no parity, 1 stop bit
    outb(COM1_FIFO,       0xC7);  // Enable FIFO, clear, 14-byte threshold
    outb(COM1_MODEM_CTRL, 0x0B);  // IRQs enabled, RTS/DSR set

    // Test: loopback mode
    outb(COM1_MODEM_CTRL, 0x1E);  // Loopback mode
    outb(COM1_DATA, 0xAE);        // Send test byte

    if inb(COM1_DATA) != 0xAE {
        // Serial port not working — can't do much about it
        return;
    }

    // Normal operation mode
    outb(COM1_MODEM_CTRL, 0x0F);
}

// =============================================================================
// Transmit
// =============================================================================

fn is_transmit_empty() -> bool {
    return (inb(COM1_LINE_STAT) & 0x20) != 0;
}

pub fn write_char(c: u8) -> void {
    while !is_transmit_empty() {
        // Busy wait
    }
    outb(COM1_DATA, c);
}

pub fn write(data: *u8, length: usize) -> void {
    for i in 0..length {
        write_char((data + i).*);
    }
}

pub fn print(s: *u8) -> void {
    let mut i: usize = 0;
    while (s + i).* != 0 {
        write_char((s + i).*);
        i = i + 1;
    }
}

pub fn println(s: *u8) -> void {
    print(s);
    write_char(0x0D);  // CR
    write_char(0x0A);  // LF
}

// =============================================================================
// Receive
// =============================================================================

fn is_data_available() -> bool {
    return (inb(COM1_LINE_STAT) & 0x01) != 0;
}

pub fn read_char() -> u8 {
    while !is_data_available() {
        // Busy wait
    }
    return inb(COM1_DATA);
}

// =============================================================================
// Hex/Decimal Printing (for debugging)
// =============================================================================

const HEX_CHARS: *u8 = "0123456789abcdef";

pub fn print_hex(value: u64) -> void {
    print("0x");
    let mut started: bool = false;
    for i in 0..16 {
        let nibble: u8 = cast(u8, (value >> cast(u64, (15 - i) * 4)) & 0xF);
        if nibble != 0 || started || i == 15 {
            write_char((HEX_CHARS + cast(usize, nibble)).*);
            started = true;
        }
    }
}

pub fn print_dec(value: usize) -> void {
    if value == 0 {
        write_char(0x30);  // '0'
        return;
    }

    let mut buf: [u8; 20];
    let mut i: usize = 0;
    let mut v: usize = value;

    while v > 0 {
        buf[i] = cast(u8, (v % 10) + 0x30);
        v = v / 10;
        i = i + 1;
    }

    // Print in reverse
    while i > 0 {
        i = i - 1;
        write_char(buf[i]);
    }
}
