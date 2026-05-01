// =============================================================================
// glowieStopper Kernel — PIC (Programmable Interrupt Controller) Driver
// =============================================================================
// Initializes the 8259A PIC (master + slave) and remaps IRQs to
// interrupt vectors 32-47 to avoid conflicts with CPU exceptions.
// =============================================================================

module kernel.drivers.pic;

// =============================================================================
// PIC Ports
// =============================================================================
const PIC1_CMD:  u16 = 0x20;
const PIC1_DATA: u16 = 0x21;
const PIC2_CMD:  u16 = 0xA0;
const PIC2_DATA: u16 = 0xA1;

// ICW (Initialization Command Words)
const ICW1_INIT: u8 = 0x10;
const ICW1_ICW4: u8 = 0x01;
const ICW4_8086: u8 = 0x01;

// OCW (Operation Command Words)
const PIC_EOI:   u8 = 0x20;

// =============================================================================
// I/O Helpers
// =============================================================================
fn outb(port: u16, value: u8) -> void {
    asm { "out dx, al" : : "d"(port), "a"(value) : }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm { "in al, dx" : "=a"(result) : "d"(port) : }
    return result;
}

fn io_wait() -> void {
    // Small delay by writing to unused port
    outb(0x80, 0);
}

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Save masks
    let mask1: u8 = inb(PIC1_DATA);
    let mask2: u8 = inb(PIC2_DATA);

    // ICW1: Start initialization sequence
    outb(PIC1_CMD, ICW1_INIT | ICW1_ICW4);
    io_wait();
    outb(PIC2_CMD, ICW1_INIT | ICW1_ICW4);
    io_wait();

    // ICW2: Remap IRQs
    outb(PIC1_DATA, 32);    // Master PIC: IRQ 0-7 → INT 32-39
    io_wait();
    outb(PIC2_DATA, 40);    // Slave PIC:  IRQ 8-15 → INT 40-47
    io_wait();

    // ICW3: Cascade configuration
    outb(PIC1_DATA, 4);     // Master: slave on IRQ2 (bit 2)
    io_wait();
    outb(PIC2_DATA, 2);     // Slave: cascade identity 2
    io_wait();

    // ICW4: 8086 mode
    outb(PIC1_DATA, ICW4_8086);
    io_wait();
    outb(PIC2_DATA, ICW4_8086);
    io_wait();

    // Mask all IRQs initially (will be unmasked individually as drivers init)
    outb(PIC1_DATA, 0xFB);  // Unmask IRQ2 (cascade) only
    outb(PIC2_DATA, 0xFF);  // Mask all slave IRQs
}

// =============================================================================
// IRQ Mask/Unmask
// =============================================================================

pub fn unmask(irq: u8) -> void {
    if irq < 8 {
        let mask: u8 = inb(PIC1_DATA);
        outb(PIC1_DATA, mask & ~(1 << irq));
    } else {
        let mask: u8 = inb(PIC2_DATA);
        outb(PIC2_DATA, mask & ~(1 << (irq - 8)));
    }
}

pub fn mask(irq: u8) -> void {
    if irq < 8 {
        let mask: u8 = inb(PIC1_DATA);
        outb(PIC1_DATA, mask | (1 << irq));
    } else {
        let mask: u8 = inb(PIC2_DATA);
        outb(PIC2_DATA, mask | (1 << (irq - 8)));
    }
}

// =============================================================================
// End of Interrupt
// =============================================================================

pub fn send_eoi(irq: u8) -> void {
    if irq >= 8 {
        outb(PIC2_CMD, PIC_EOI);  // Acknowledge slave PIC
    }
    outb(PIC1_CMD, PIC_EOI);      // Acknowledge master PIC
}

// =============================================================================
// Spurious IRQ check
// =============================================================================

pub fn is_spurious(irq: u8) -> bool {
    if irq == 7 {
        // Check ISR of master PIC
        outb(PIC1_CMD, 0x0B);  // Read ISR
        return (inb(PIC1_CMD) & 0x80) == 0;
    }
    if irq == 15 {
        // Check ISR of slave PIC
        outb(PIC2_CMD, 0x0B);
        if (inb(PIC2_CMD) & 0x80) == 0 {
            // Spurious from slave — still need to EOI master
            outb(PIC1_CMD, PIC_EOI);
            return true;
        }
    }
    return false;
}
