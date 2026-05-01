// =============================================================================
// glowieStopper Linker — tExe Format Writer
// =============================================================================
// Writes the tExe (.texe) executable format.
//
// tExe layout:
//   [Header]
//   [Program Headers (segments)]
//   [.text data]
//   [.data data]
//   (.bss is implied by memsz > filesz in data segment)
// =============================================================================

module toolchain.tlink.texe;

import lib.io.file;
import lib.core.mem;
import lib.io.print;

// =============================================================================
// tExe Header
// =============================================================================
pub struct TexeHeader {
    magic:        [u8; 4],   // "TEXE"
    version:      u16,
    arch:         u16,        // 1=x86_64
    entry:        u64,        // Entry point virtual address
    phdr_offset:  u32,        // Offset of program headers
    phdr_count:   u16,        // Number of program headers
    flags:        u16,
}

pub struct TexeSegment {
    type:     u32,        // 1=LOAD
    flags:    u32,        // 1=R, 2=W, 4=X
    offset:   u64,        // File offset
    vaddr:    u64,        // Virtual address
    filesz:   u64,        // Size in file
    memsz:    u64,        // Size in memory (>= filesz for bss)
    align:    u64,
}

// =============================================================================
// Write tExe
// =============================================================================
pub fn write(
    path: *u8,
    entry: u64,
    text: *u8, text_size: usize, text_base: u64,
    data: *u8, data_size: usize, data_base: u64,
    bss_size: usize, bss_base: u64
) -> i32 {
    let f: file.File = file.open(path, file.O_WRONLY | file.O_CREATE | file.O_TRUNC);
    if !file.is_valid(&f) {
        return -1;
    }

    let header_size: usize = sizeof(TexeHeader);
    let segment_size: usize = sizeof(TexeSegment);
    let num_segments: u16 = 2;  // text + data (bss folded into data segment)

    let phdr_off: u32 = cast(u32, header_size);
    let segments_total: usize = cast(usize, num_segments) * segment_size;
    let text_file_off: u64 = cast(u64, header_size + segments_total);
    let data_file_off: u64 = text_file_off + cast(u64, text_size);

    // Write header
    let mut hdr: TexeHeader;
    hdr.magic[0] = 'T'; hdr.magic[1] = 'E'; hdr.magic[2] = 'X'; hdr.magic[3] = 'E';
    hdr.version = 1;
    hdr.arch = 1;  // x86_64
    hdr.entry = entry;
    hdr.phdr_offset = phdr_off;
    hdr.phdr_count = num_segments;
    hdr.flags = 0;

    file.write(&f, cast(*u8, &hdr), header_size);

    // Write text segment header (R+X)
    let mut text_seg: TexeSegment;
    text_seg.type  = 1;
    text_seg.flags = 5;  // R+X
    text_seg.offset = text_file_off;
    text_seg.vaddr  = text_base;
    text_seg.filesz = cast(u64, text_size);
    text_seg.memsz  = cast(u64, text_size);
    text_seg.align  = 0x1000;

    file.write(&f, cast(*u8, &text_seg), segment_size);

    // Write data segment header (R+W, includes bss via memsz)
    let mut data_seg: TexeSegment;
    data_seg.type  = 1;
    data_seg.flags = 3;  // R+W
    data_seg.offset = data_file_off;
    data_seg.vaddr  = data_base;
    data_seg.filesz = cast(u64, data_size);
    data_seg.memsz  = cast(u64, data_size + bss_size);
    data_seg.align  = 0x1000;

    file.write(&f, cast(*u8, &data_seg), segment_size);

    // Write text data
    if text_size > 0 {
        file.write(&f, text, text_size);
    }

    // Write data data
    if data_size > 0 {
        file.write(&f, data, data_size);
    }

    file.close(&mut f);
    return 0;
}

// =============================================================================
// Read tExe (for the kernel's binary loader)
// =============================================================================
pub fn read_header(data: *u8, len: usize, hdr: *mut TexeHeader) -> bool {
    if len < sizeof(TexeHeader) { return false; }

    mem.copy(cast(*mut u8, hdr), data, sizeof(TexeHeader));

    if hdr.*.magic[0] != 'T' || hdr.*.magic[1] != 'E' ||
       hdr.*.magic[2] != 'X' || hdr.*.magic[3] != 'E' {
        return false;
    }

    return true;
}

pub fn read_segment(data: *u8, hdr: *TexeHeader, index: u16, seg: *mut TexeSegment) -> bool {
    if index >= hdr.*.phdr_count { return false; }

    let offset: usize = cast(usize, hdr.*.phdr_offset) + cast(usize, index) * sizeof(TexeSegment);
    mem.copy(cast(*mut u8, seg), data + offset, sizeof(TexeSegment));

    return true;
}
