// =============================================================================
// glowieStopper Linker (tlink) — Main
// =============================================================================
// Links one or more tObj (.tobj) files into a tExe (.texe) executable.
//
// Usage: tlink input1.tobj [input2.tobj ...] -o output.texe
//
// Steps:
//   1. Load all .tobj files
//   2. Collect and merge sections (.text, .data, .bss)
//   3. Build global symbol table
//   4. Resolve all relocations
//   5. Write tExe output with final layout
// =============================================================================

module toolchain.tlink.main;

import toolchain.tlink.texe;
import toolchain.tasm.elf;
import lib.io.file;
import lib.io.print;
import lib.core.string;
import lib.core.mem;
import lib.sys.process;

// =============================================================================
// Loaded Object File
// =============================================================================
const MAX_OBJECTS: usize = 64;

struct LoadedObject {
    text:       [u8; 262144],  // 256KB text
    text_size:  usize,
    data:       [u8; 131072],  // 128KB data
    data_size:  usize,
    bss_size:   usize,

    // Offsets after merging
    text_base:  u64,
    data_base:  u64,
    bss_base:   u64,

    header:     elf.TobjHeader,
}

let mut objects: [LoadedObject; 64];
let mut obj_count: usize = 0;

// =============================================================================
// Global Symbol Table
// =============================================================================
const MAX_SYMBOLS: usize = 8192;

struct GlobalSymbol {
    name:    [u8; 64],
    address: u64,
    section: u8,
    defined: bool,
}

let mut symbols:      [GlobalSymbol; 8192];
let mut symbol_count: usize = 0;

fn find_symbol(name: *u8) -> *GlobalSymbol {
    for i in 0..symbol_count {
        if string.equal(&symbols[i].name[0], name) {
            return &symbols[i];
        }
    }
    return null;
}

fn add_symbol(name: *u8, address: u64, section: u8) -> void {
    let existing: *GlobalSymbol = find_symbol(name);
    if existing != null {
        if !existing.*.defined {
            existing.*.address = address;
            existing.*.section = section;
            existing.*.defined = true;
        }
        return;
    }

    if symbol_count >= MAX_SYMBOLS { return; }
    string.copy_n(&mut symbols[symbol_count].name[0], name, 63);
    symbols[symbol_count].address = address;
    symbols[symbol_count].section = section;
    symbols[symbol_count].defined = true;
    symbol_count = symbol_count + 1;
}

// =============================================================================
// Merged Output
// =============================================================================
const MAX_OUTPUT: usize = 4194304;  // 4MB

let mut output_text: [u8; 2097152];  // 2MB
let mut output_text_size: usize = 0;

let mut output_data: [u8; 1048576];  // 1MB
let mut output_data_size: usize = 0;

let mut output_bss_size: usize = 0;

// =============================================================================
// Main Entry Point
// =============================================================================
pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    if args.*.argc < 2 {
        print.eprintln("glowieStopper Linker v0.1.0");
        print.eprintln("Usage: tlink <input.tobj> [...] -o <output.texe>");
        return 1;
    }

    let mut output_path: *u8 = null;

    // Collect input files and flags
    let mut input_paths: [*u8; 64];
    let mut input_count: usize = 0;

    let mut i: u32 = 1;
    while i < args.*.argc {
        let arg: *u8 = process.get_arg(i);
        if string.equal(arg, "-o") {
            i = i + 1;
            output_path = process.get_arg(i);
        } else {
            if input_count < 64 {
                input_paths[input_count] = arg;
                input_count = input_count + 1;
            }
        }
        i = i + 1;
    }

    if output_path == null {
        output_path = "a.texe";
    }

    if input_count == 0 {
        print.eprintln("Error: no input files");
        return 1;
    }

    // =========================================================================
    // Phase 1: Load Objects
    // =========================================================================
    for i in 0..input_count {
        if !load_object(input_paths[i]) {
            return 1;
        }
    }

    // =========================================================================
    // Phase 2: Merge Sections
    // =========================================================================
    // Layout: .text at 0x400000, .data follows, .bss follows data
    let text_base: u64 = 0x400000;
    let mut current_offset: u64 = text_base;

    for i in 0..obj_count {
        objects[i].text_base = current_offset;
        mem.copy(&mut output_text[output_text_size],
                 &objects[i].text[0], objects[i].text_size);
        output_text_size = output_text_size + objects[i].text_size;
        current_offset = current_offset + cast(u64, objects[i].text_size);
    }

    // Align data to page
    current_offset = (current_offset + 0xFFF) & ~0xFFF;
    let data_base: u64 = current_offset;

    for i in 0..obj_count {
        objects[i].data_base = current_offset;
        mem.copy(&mut output_data[output_data_size],
                 &objects[i].data[0], objects[i].data_size);
        output_data_size = output_data_size + objects[i].data_size;
        current_offset = current_offset + cast(u64, objects[i].data_size);
    }

    current_offset = (current_offset + 0xFFF) & ~0xFFF;
    let bss_base: u64 = current_offset;
    for i in 0..obj_count {
        objects[i].bss_base = current_offset;
        output_bss_size = output_bss_size + objects[i].bss_size;
        current_offset = current_offset + cast(u64, objects[i].bss_size);
    }

    // =========================================================================
    // Phase 3: Build Global Symbol Table
    // =========================================================================
    // TODO: Read symbols from each .tobj and register with resolved addresses

    // =========================================================================
    // Phase 4: Resolve Relocations
    // =========================================================================
    // TODO: Read relocs from each .tobj and patch merged text/data

    // =========================================================================
    // Phase 5: Write Executable
    // =========================================================================
    let entry: u64 = text_base;  // Default entry = start of .text

    let result: i32 = texe.write(
        output_path, entry,
        &output_text[0], output_text_size, text_base,
        &output_data[0], output_data_size, data_base,
        output_bss_size, bss_base
    );

    if result != 0 {
        print.eprintln("Error: failed to write output.");
        return 1;
    }

    print.print("tlink: ");
    print.print_u64(cast(u64, input_count));
    print.print(" object(s) → ");
    print.println(output_path);

    return 0;
}

// =============================================================================
// Load Object File
// =============================================================================
fn load_object(path: *u8) -> bool {
    if obj_count >= MAX_OBJECTS {
        print.eprintln("Error: too many input objects");
        return false;
    }

    let f: file.File = file.open(path, file.O_RDONLY);
    if !file.is_valid(&f) {
        print.eprint("Error: cannot open ");
        print.eprintln(path);
        return false;
    }

    let obj: *mut LoadedObject = &mut objects[obj_count];

    // Read header
    let hdr_bytes: i64 = file.read(&f, cast(*mut u8, &mut obj.*.header),
                                     sizeof(elf.TobjHeader));
    if hdr_bytes < cast(i64, sizeof(elf.TobjHeader)) {
        print.eprint("Error: invalid object header in ");
        print.eprintln(path);
        file.close(&mut f);
        return false;
    }

    // Verify magic
    if obj.*.header.magic[0] != 'T' || obj.*.header.magic[1] != 'O' ||
       obj.*.header.magic[2] != 'B' || obj.*.header.magic[3] != 'J' {
        print.eprint("Error: not a tObj file: ");
        print.eprintln(path);
        file.close(&mut f);
        return false;
    }

    // Read text section
    obj.*.text_size = cast(usize, obj.*.header.text_size);
    if obj.*.text_size > 0 {
        file.read(&f, &mut obj.*.text[0], obj.*.text_size);
    }

    // Read data section
    obj.*.data_size = cast(usize, obj.*.header.data_size);
    if obj.*.data_size > 0 {
        file.read(&f, &mut obj.*.data[0], obj.*.data_size);
    }

    obj.*.bss_size = cast(usize, obj.*.header.bss_size);

    file.close(&mut f);
    obj_count = obj_count + 1;

    print.print("  Loaded: ");
    print.println(path);

    return true;
}
