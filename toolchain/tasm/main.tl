// =============================================================================
// glowieStopper Assembler (tasm) — Main
// =============================================================================
// Two-pass x86_64 assembler. Reads .asm files, outputs tObj (.tobj).
// Once self-hosting, tasm is written in tLang and assembled by itself.
//
// Usage:  tasm input.asm -o output.tobj
// =============================================================================

module toolchain.tasm.main;

import toolchain.tasm.lexer;
import toolchain.tasm.encoder;
import toolchain.tasm.elf;
import lib.io.file;
import lib.io.print;
import lib.io.stream;
import lib.core.string;
import lib.core.mem;
import lib.sys.process;

// =============================================================================
// Symbol Table
// =============================================================================
const MAX_SYMBOLS: usize = 4096;

struct Symbol {
    name:    [u8; 64],
    offset:  u64,
    section: u8,       // 0=text, 1=data, 2=bss
    is_global: bool,
    defined: bool,
}

let mut symbols: [Symbol; 4096];
let mut symbol_count: usize = 0;

fn find_symbol(name: *u8) -> *mut Symbol {
    for i in 0..symbol_count {
        if string.equal(&symbols[i].name[0], name) {
            return &mut symbols[i];
        }
    }
    return null;
}

fn add_symbol(name: *u8, offset: u64, section: u8, global: bool) -> *mut Symbol {
    let existing: *mut Symbol = find_symbol(name);
    if existing != null {
        if existing.*.defined {
            print.eprint("Error: duplicate symbol: ");
            print.eprintln(name);
            return null;
        }
        existing.*.offset = offset;
        existing.*.section = section;
        existing.*.defined = true;
        return existing;
    }

    if symbol_count >= MAX_SYMBOLS {
        print.eprintln("Error: symbol table full");
        return null;
    }

    let sym: *mut Symbol = &mut symbols[symbol_count];
    string.copy_n(&mut sym.*.name[0], name, 63);
    sym.*.offset = offset;
    sym.*.section = section;
    sym.*.is_global = global;
    sym.*.defined = true;
    symbol_count = symbol_count + 1;

    return sym;
}

// =============================================================================
// Relocation Table
// =============================================================================
const MAX_RELOCS: usize = 8192;

struct Relocation {
    offset:      u64,      // Location in code to patch
    symbol_name: [u8; 64], // Target symbol
    type:        u8,       // 0=abs64, 1=rel32, 2=rel8
    addend:      i64,
}

let mut relocs: [Relocation; 8192];
let mut reloc_count: usize = 0;

fn add_reloc(offset: u64, name: *u8, type: u8, addend: i64) -> void {
    if reloc_count >= MAX_RELOCS {
        print.eprintln("Error: relocation table full");
        return;
    }
    string.copy_n(&mut relocs[reloc_count].symbol_name[0], name, 63);
    relocs[reloc_count].offset = offset;
    relocs[reloc_count].type = type;
    relocs[reloc_count].addend = addend;
    reloc_count = reloc_count + 1;
}

// =============================================================================
// Output Buffers
// =============================================================================
const MAX_CODE_SIZE: usize = 1024 * 1024;  // 1MB code
const MAX_DATA_SIZE: usize = 512 * 1024;   // 512KB data

let mut code: [u8; 1048576];   // .text section
let mut code_size: usize = 0;

let mut data: [u8; 524288];    // .data section
let mut data_size: usize = 0;

let mut bss_size: usize = 0;

fn emit_byte(b: u8) -> void {
    if code_size < MAX_CODE_SIZE {
        code[code_size] = b;
        code_size = code_size + 1;
    }
}

fn emit_u16(v: u16) -> void {
    emit_byte(cast(u8, v & 0xFF));
    emit_byte(cast(u8, (v >> 8) & 0xFF));
}

fn emit_u32(v: u32) -> void {
    emit_byte(cast(u8, v & 0xFF));
    emit_byte(cast(u8, (v >> 8) & 0xFF));
    emit_byte(cast(u8, (v >> 16) & 0xFF));
    emit_byte(cast(u8, (v >> 24) & 0xFF));
}

fn emit_u64(v: u64) -> void {
    emit_u32(cast(u32, v & 0xFFFFFFFF));
    emit_u32(cast(u32, (v >> 32) & 0xFFFFFFFF));
}

fn emit_data_byte(b: u8) -> void {
    if data_size < MAX_DATA_SIZE {
        data[data_size] = b;
        data_size = data_size + 1;
    }
}

// =============================================================================
// Assembler — Two-Pass
// =============================================================================

fn pass1(tokens: *lexer.TokenList) -> bool {
    // Pass 1: Calculate label offsets and sizes
    let mut pc: u64 = 0;
    let mut i: usize = 0;

    while i < tokens.*.count {
        let tok: *lexer.Token = &tokens.*.tokens[i];

        if tok.*.type == lexer.TOK_LABEL {
            add_symbol(&tok.*.text[0], pc, 0, false);
        } else if tok.*.type == lexer.TOK_DIRECTIVE {
            if string.equal(&tok.*.text[0], "global") {
                i = i + 1;
                if i < tokens.*.count {
                    let sym: *mut Symbol = find_symbol(&tokens.*.tokens[i].text[0]);
                    if sym != null {
                        sym.*.is_global = true;
                    } else {
                        // Forward declaration
                        let s: *mut Symbol = add_symbol(&tokens.*.tokens[i].text[0], 0, 0, true);
                        if s != null { s.*.defined = false; }
                    }
                }
            } else if string.equal(&tok.*.text[0], "db") {
                // Count data bytes
                i = i + 1;
                while i < tokens.*.count && tokens.*.tokens[i].type != lexer.TOK_NEWLINE {
                    pc = pc + 1;
                    i = i + 1;
                }
                i = i - 1;  // Will be incremented at loop end
            }
        } else if tok.*.type == lexer.TOK_INSTRUCTION {
            let size: usize = encoder.estimate_size(&tok.*.text[0], tokens, i);
            pc = pc + cast(u64, size);
        }

        i = i + 1;
    }

    return true;
}

fn pass2(tokens: *lexer.TokenList) -> bool {
    // Pass 2: Emit actual machine code
    let mut i: usize = 0;

    while i < tokens.*.count {
        let tok: *lexer.Token = &tokens.*.tokens[i];

        if tok.*.type == lexer.TOK_INSTRUCTION {
            let bytes_emitted: usize = encoder.encode(
                &tok.*.text[0], tokens, i,
                &mut code[0], &mut code_size
            );
            if bytes_emitted == 0 {
                print.eprint("Error encoding: ");
                print.eprintln(&tok.*.text[0]);
                return false;
            }
        } else if tok.*.type == lexer.TOK_DIRECTIVE {
            if string.equal(&tok.*.text[0], "db") {
                i = i + 1;
                while i < tokens.*.count && tokens.*.tokens[i].type != lexer.TOK_NEWLINE {
                    if tokens.*.tokens[i].type == lexer.TOK_NUMBER {
                        emit_byte(cast(u8, tokens.*.tokens[i].value));
                    } else if tokens.*.tokens[i].type == lexer.TOK_STRING {
                        let s: *u8 = &tokens.*.tokens[i].text[0];
                        let mut j: usize = 0;
                        while (s + j).* != 0 {
                            emit_byte((s + j).*);
                            j = j + 1;
                        }
                    }
                    i = i + 1;
                }
                i = i - 1;
            } else if string.equal(&tok.*.text[0], "section") {
                // Section switching handled by tracking current section
            }
        }

        i = i + 1;
    }

    return true;
}

// =============================================================================
// Main Entry Point
// =============================================================================
pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    if args.*.argc < 3 {
        print.eprintln("Usage: tasm <input.asm> -o <output.tobj>");
        return 1;
    }

    let input_path: *u8 = process.get_arg(1);
    let output_path: *u8 = null;

    // Parse arguments
    let mut i: u32 = 2;
    while i < args.*.argc {
        let arg: *u8 = process.get_arg(i);
        if string.equal(arg, "-o") {
            i = i + 1;
            output_path = process.get_arg(i);
        }
        i = i + 1;
    }

    if output_path == null {
        print.eprintln("Error: no output file specified (-o)");
        return 1;
    }

    // Read input file
    let input: file.File = file.open(input_path, file.O_RDONLY);
    if !file.is_valid(&input) {
        print.eprint("Error: cannot open ");
        print.eprintln(input_path);
        return 1;
    }

    let mut src: [u8; 1048576];  // 1MB source buffer
    let src_len: i64 = file.read_all(&input, &mut src[0], 1048576);
    file.close(&mut input);

    if src_len <= 0 {
        print.eprintln("Error: empty or unreadable input");
        return 1;
    }

    // Tokenize
    let mut tokens: lexer.TokenList;
    lexer.tokenize(&src[0], cast(usize, src_len), &mut tokens);

    // Pass 1: symbol resolution
    if !pass1(&tokens) {
        return 1;
    }

    // Pass 2: code generation
    if !pass2(&tokens) {
        return 1;
    }

    // Resolve relocations
    for r in 0..reloc_count {
        let sym: *Symbol = find_symbol(&relocs[r].symbol_name[0]);
        if sym == null || !sym.*.defined {
            print.eprint("Error: undefined symbol: ");
            print.eprintln(&relocs[r].symbol_name[0]);
            return 1;
        }
        // Patch code
        let target: u64 = sym.*.offset + cast(u64, relocs[r].addend);
        let patch_at: usize = cast(usize, relocs[r].offset);

        switch relocs[r].type {
            case 0: {  // abs64
                let ptr: *mut u64 = cast(*mut u64, &mut code[patch_at]);
                ptr.* = target;
            }
            case 1: {  // rel32
                let rel: i32 = cast(i32, cast(i64, target) - cast(i64, relocs[r].offset + 4));
                let ptr: *mut i32 = cast(*mut i32, &mut code[patch_at]);
                ptr.* = rel;
            }
            case 2: {  // rel8
                let rel: i8 = cast(i8, cast(i64, target) - cast(i64, relocs[r].offset + 1));
                code[patch_at] = cast(u8, rel);
            }
        }
    }

    // Write output as tObj
    let result: i32 = elf.write_tobj(
        output_path,
        &code[0], code_size,
        &data[0], data_size,
        bss_size,
        &symbols[0], symbol_count,
        &relocs[0], reloc_count
    );

    if result == 0 {
        print.print("tasm: ");
        print.print(input_path);
        print.print(" -> ");
        print.println(output_path);
    }

    return result;
}
