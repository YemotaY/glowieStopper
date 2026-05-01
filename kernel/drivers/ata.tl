// =============================================================================
// glowieStopper Kernel — ATA PIO Disk Driver
// =============================================================================
// Read/write sectors from ATA hard drives using PIO (Programmed I/O).
// Supports LBA28 addressing (up to 128 GB).
// =============================================================================

module kernel.drivers.ata;

import kernel.drivers.serial;

// =============================================================================
// ATA I/O Ports (Primary Controller)
// =============================================================================
const ATA_PRIMARY_DATA:     u16 = 0x1F0;
const ATA_PRIMARY_ERROR:    u16 = 0x1F1;
const ATA_PRIMARY_SECCOUNT: u16 = 0x1F2;
const ATA_PRIMARY_LBA_LO:  u16 = 0x1F3;
const ATA_PRIMARY_LBA_MID: u16 = 0x1F4;
const ATA_PRIMARY_LBA_HI:  u16 = 0x1F5;
const ATA_PRIMARY_DRIVE:   u16 = 0x1F6;
const ATA_PRIMARY_STATUS:  u16 = 0x1F7;
const ATA_PRIMARY_CMD:     u16 = 0x1F7;

// Status bits
const ATA_SR_BSY:   u8 = 0x80;  // Busy
const ATA_SR_DRDY:  u8 = 0x40;  // Drive ready
const ATA_SR_DRQ:   u8 = 0x08;  // Data request
const ATA_SR_ERR:   u8 = 0x01;  // Error

// Commands
const ATA_CMD_READ:  u8 = 0x20;
const ATA_CMD_WRITE: u8 = 0x30;
const ATA_CMD_FLUSH: u8 = 0xE7;
const ATA_CMD_IDENTIFY: u8 = 0xEC;

fn outb(port: u16, value: u8) -> void {
    asm { "out dx, al" : : "d"(port), "a"(value) : }
}

fn inb(port: u16) -> u8 {
    let result: u8;
    asm { "in al, dx" : "=a"(result) : "d"(port) : }
    return result;
}

fn insw(port: u16, buffer: *mut u16, count: usize) -> void {
    asm {
        "rep insw"
        : "=D"(buffer), "=c"(count)
        : "d"(port), "0"(buffer), "1"(count)
        : "memory"
    }
}

fn outsw(port: u16, buffer: *u16, count: usize) -> void {
    asm {
        "rep outsw"
        : "=S"(buffer), "=c"(count)
        : "d"(port), "0"(buffer), "1"(count)
        :
    }
}

// =============================================================================
// State
// =============================================================================
let mut drive_present: bool = false;
let mut drive_size_sectors: u64 = 0;

// =============================================================================
// Initialization
// =============================================================================
pub fn init() -> void {
    // Try to identify drive 0
    drive_present = identify(0);

    if drive_present {
        serial.print("    ATA: Drive detected, ");
        serial.print_dec(cast(usize, drive_size_sectors / 2048));
        serial.println(" MB");
    } else {
        serial.println("    ATA: No drive detected.");
    }
}

fn identify(drive: u8) -> bool {
    // Select drive
    outb(ATA_PRIMARY_DRIVE, 0xA0 | (drive << 4));

    // Zero out ports
    outb(ATA_PRIMARY_SECCOUNT, 0);
    outb(ATA_PRIMARY_LBA_LO, 0);
    outb(ATA_PRIMARY_LBA_MID, 0);
    outb(ATA_PRIMARY_LBA_HI, 0);

    // Send IDENTIFY
    outb(ATA_PRIMARY_CMD, ATA_CMD_IDENTIFY);

    // Check if drive exists
    let status: u8 = inb(ATA_PRIMARY_STATUS);
    if status == 0 {
        return false;  // No drive
    }

    // Wait for BSY to clear
    while (inb(ATA_PRIMARY_STATUS) & ATA_SR_BSY) != 0 {}

    // Check for ATAPI/SATA
    if inb(ATA_PRIMARY_LBA_MID) != 0 || inb(ATA_PRIMARY_LBA_HI) != 0 {
        return false;  // Not ATA
    }

    // Wait for DRQ or ERR
    while true {
        let s: u8 = inb(ATA_PRIMARY_STATUS);
        if (s & ATA_SR_ERR) != 0 { return false; }
        if (s & ATA_SR_DRQ) != 0 { break; }
    }

    // Read identify data (256 words = 512 bytes)
    let mut ident_buf: [u16; 256];
    insw(ATA_PRIMARY_DATA, &mut ident_buf[0], 256);

    // Word 60-61: Total addressable sectors (LBA28)
    drive_size_sectors = cast(u64, ident_buf[60]) | (cast(u64, ident_buf[61]) << 16);

    return true;
}

// =============================================================================
// Read Sectors
// =============================================================================

/// Read `count` sectors starting at `lba` into `buffer`.
/// Returns 0 on success, -1 on error.
pub fn read_sectors(lba: u64, count: u32, buffer: *mut u8) -> i32 {
    if !drive_present {
        return -1;
    }

    let mut buf_offset: usize = 0;

    for i in 0..count {
        let sector_lba: u64 = lba + cast(u64, i);

        if wait_ready() < 0 {
            return -1;
        }

        // Select drive + LBA bits 24-27
        outb(ATA_PRIMARY_DRIVE, cast(u8, 0xE0 | ((sector_lba >> 24) & 0x0F)));

        // Sector count = 1
        outb(ATA_PRIMARY_SECCOUNT, 1);

        // LBA address
        outb(ATA_PRIMARY_LBA_LO, cast(u8, sector_lba & 0xFF));
        outb(ATA_PRIMARY_LBA_MID, cast(u8, (sector_lba >> 8) & 0xFF));
        outb(ATA_PRIMARY_LBA_HI, cast(u8, (sector_lba >> 16) & 0xFF));

        // Send read command
        outb(ATA_PRIMARY_CMD, ATA_CMD_READ);

        // Wait for data
        if wait_data() < 0 {
            return -1;
        }

        // Read 256 words (512 bytes)
        let dest: *mut u16 = cast(*mut u16, buffer + buf_offset);
        insw(ATA_PRIMARY_DATA, dest, 256);

        buf_offset = buf_offset + 512;
    }

    return 0;
}

// =============================================================================
// Write Sectors
// =============================================================================

pub fn write_sectors(lba: u64, count: u32, buffer: *u8) -> i32 {
    if !drive_present {
        return -1;
    }

    let mut buf_offset: usize = 0;

    for i in 0..count {
        let sector_lba: u64 = lba + cast(u64, i);

        if wait_ready() < 0 {
            return -1;
        }

        outb(ATA_PRIMARY_DRIVE, cast(u8, 0xE0 | ((sector_lba >> 24) & 0x0F)));
        outb(ATA_PRIMARY_SECCOUNT, 1);
        outb(ATA_PRIMARY_LBA_LO, cast(u8, sector_lba & 0xFF));
        outb(ATA_PRIMARY_LBA_MID, cast(u8, (sector_lba >> 8) & 0xFF));
        outb(ATA_PRIMARY_LBA_HI, cast(u8, (sector_lba >> 16) & 0xFF));

        outb(ATA_PRIMARY_CMD, ATA_CMD_WRITE);

        if wait_data() < 0 {
            return -1;
        }

        let src: *u16 = cast(*u16, buffer + buf_offset);
        outsw(ATA_PRIMARY_DATA, src, 256);

        buf_offset = buf_offset + 512;
    }

    // Flush cache
    outb(ATA_PRIMARY_CMD, ATA_CMD_FLUSH);
    wait_ready();

    return 0;
}

// =============================================================================
// Helpers
// =============================================================================

fn wait_ready() -> i32 {
    let mut timeout: u32 = 100000;
    while timeout > 0 {
        let status: u8 = inb(ATA_PRIMARY_STATUS);
        if (status & ATA_SR_BSY) == 0 && (status & ATA_SR_DRDY) != 0 {
            return 0;
        }
        timeout = timeout - 1;
    }
    return -1;
}

fn wait_data() -> i32 {
    let mut timeout: u32 = 100000;
    while timeout > 0 {
        let status: u8 = inb(ATA_PRIMARY_STATUS);
        if (status & ATA_SR_ERR) != 0 { return -1; }
        if (status & ATA_SR_DRQ) != 0 { return 0; }
        timeout = timeout - 1;
    }
    return -1;
}

pub fn get_size_mb() -> u64 {
    return drive_size_sectors / 2048;
}
