// =============================================================================
// glowieStopper Assembler (tasm) — Object File Output
// =============================================================================
// Writes tObj (.tobj) format — the native relocatable object format.
//
// tObj layout:
//   [Header]
//   [Text section data]
//   [Data section data]
//   [Symbol table]
//   [Relocation table]
// =============================================================================

module toolchain.tasm.elf;

import lib.io.file;
import lib.core.mem;
import lib.core.string;

// =============================================================================
// tObj Header
// =============================================================================
pub struct TobjHeader {
    magic:       [u8; 4],   // "TOBJ"
    version:     u16,        // 1
    arch:        u16,        // 1=x86_64
    text_offset: u32,
    text_size:   u32,
    data_offset: u32,
    data_size:   u32,
    bss_size:    u32,
    sym_offset:  u32,
    sym_count:   u32,
    rel_offset:  u32,
    rel_count:   u32,
}

pub struct TobjSymbol {
    name:    [u8; 64],
    offset:  u64,
    section: u8,        // 0=text, 1=data, 2=bss, 3=undef
    flags:   u8,        // bit 0: global
    _pad:    [u8; 6],
}

pub struct TobjReloc {
    offset:      u64,
    symbol_idx:  u32,
    type:        u8,     // 0=abs64, 1=rel32, 2=rel8
    _pad:        [u8; 3],
    addend:      i64,
}

// =============================================================================
// Write .tobj file
// =============================================================================
pub fn write_tobj(
    path: *u8,
    text: *u8, text_size: usize,
    data: *u8, data_size: usize,
    bss_size: usize,
    symbols: *void, sym_count: usize,
    relocs: *void, reloc_count: usize
) -> i32 {
    let f: file.File = file.open(path, file.O_WRONLY | file.O_CREATE | file.O_TRUNC);
    if !file.is_valid(&f) {
        return -1;
    }

    let header_size: u32 = cast(u32, sizeof(TobjHeader));

    // Build header
    let mut hdr: TobjHeader;
    hdr.magic[0] = 'T'; hdr.magic[1] = 'O'; hdr.magic[2] = 'B'; hdr.magic[3] = 'J';
    hdr.version = 1;
    hdr.arch = 1;

    hdr.text_offset = header_size;
    hdr.text_size   = cast(u32, text_size);

    hdr.data_offset = hdr.text_offset + hdr.text_size;
    hdr.data_size   = cast(u32, data_size);

    hdr.bss_size = cast(u32, bss_size);

    // Symbol table follows data
    hdr.sym_offset = hdr.data_offset + hdr.data_size;
    hdr.sym_count  = cast(u32, sym_count);

    // Relocation table follows symbols
    let sym_table_size: u32 = cast(u32, sym_count) * cast(u32, sizeof(TobjSymbol));
    hdr.rel_offset = hdr.sym_offset + sym_table_size;
    hdr.rel_count  = cast(u32, reloc_count);

    // Write header
    file.write(&f, cast(*u8, &hdr), sizeof(TobjHeader));

    // Write text section
    if text_size > 0 {
        file.write(&f, text, text_size);
    }

    // Write data section
    if data_size > 0 {
        file.write(&f, data, data_size);
    }

    // Write symbol table (convert from assembler's internal format)
    // Caller passes raw symbol structs — write them as TobjSymbol
    for i in 0..sym_count {
        let mut tsym: TobjSymbol;
        mem.zero(cast(*mut u8, &mut tsym), sizeof(TobjSymbol));

        // Copy from the assembler's symbol format
        // (This is tightly coupled — the caller ensures layout compatibility)
        let src: *u8 = cast(*u8, symbols) + i * 80;  // sizeof(assembler Symbol)
        mem.copy(&mut tsym.name[0], src, 64);
        tsym.offset = (cast(*u64, src + 64)).*;
        tsym.section = (src + 72).*;
        tsym.flags = if (src + 73).* != 0 { 0x01 } else { 0x00 };

        file.write(&f, cast(*u8, &tsym), sizeof(TobjSymbol));
    }

    // Write relocation table
    for i in 0..reloc_count {
        let mut trel: TobjReloc;
        mem.zero(cast(*mut u8, &mut trel), sizeof(TobjReloc));

        let src: *u8 = cast(*u8, relocs) + i * 88;  // sizeof(assembler Relocation)
        trel.offset = (cast(*u64, src)).*;
        // Symbol name at src+8..src+72 — resolve to index
        let sym_name: *u8 = src + 8;
        trel.symbol_idx = find_symbol_index(symbols, sym_count, sym_name);
        trel.type = (src + 72).*;
        trel.addend = (cast(*i64, src + 80)).*;

        file.write(&f, cast(*u8, &trel), sizeof(TobjReloc));
    }

    file.close(&mut f);
    return 0;
}

fn find_symbol_index(symbols: *void, count: usize, name: *u8) -> u32 {
    for i in 0..count {
        let src: *u8 = cast(*u8, symbols) + i * 80;
        if string.equal(src, name) {
            return cast(u32, i);
        }
    }
    return 0xFFFFFFFF;
}
