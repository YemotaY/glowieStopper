// =============================================================================
// tLang Compiler (tlc) — Main
// =============================================================================
// Usage: tlc <input.tl> -o <output.tobj>
//
// Pipeline:  Source → Lexer → Parser → Sema → CodeGen → tObj
// =============================================================================

module lang.compiler.main;

import lang.compiler.lexer;
import lang.compiler.parser;
import lang.compiler.sema;
import lang.compiler.codegen;
import lang.compiler.ast;
import toolchain.tasm.elf;
import lib.io.file;
import lib.io.print;
import lib.core.string;
import lib.sys.process;

pub fn main() -> i32 {
    let args: *process.ProgramArgs = process.get_args();

    if args.*.argc < 2 {
        print.eprintln("tLang Compiler v0.1.0");
        print.eprintln("Usage: tlc <input.tl> [-o output.tobj]");
        return 1;
    }

    let input_path: *u8 = process.get_arg(1);
    let mut output_path: *u8 = null;

    // Parse flags
    let mut i: u32 = 2;
    while i < args.*.argc {
        let arg: *u8 = process.get_arg(i);
        if string.equal(arg, "-o") {
            i = i + 1;
            output_path = process.get_arg(i);
        }
        i = i + 1;
    }

    // Default output name: replace .tl with .tobj
    let mut default_out: [u8; 256];
    if output_path == null {
        string.copy_n(&mut default_out[0], input_path, 250);
        let dot: isize = string.find_last_char(&default_out[0], '.');
        if dot >= 0 {
            string.copy_n(&mut default_out[cast(usize, dot)], ".tobj", 6);
        } else {
            string.append(&mut default_out[0], 256, ".tobj");
        }
        output_path = &default_out[0];
    }

    // =========================================================================
    // Phase 1: Read Source
    // =========================================================================
    let input: file.File = file.open(input_path, file.O_RDONLY);
    if !file.is_valid(&input) {
        print.eprint("Error: cannot open ");
        print.eprintln(input_path);
        return 1;
    }

    let mut src: [u8; 1048576];
    let src_len: i64 = file.read_all(&input, &mut src[0], 1048576);
    file.close(&mut input);

    if src_len <= 0 {
        print.eprintln("Error: empty or unreadable source");
        return 1;
    }

    print.print("Compiling ");
    print.println(input_path);

    // =========================================================================
    // Phase 2: Lexing & Parsing
    // =========================================================================
    ast.reset_pool();

    let mut p: parser.Parser;
    parser.init(&mut p, &src[0], cast(usize, src_len));

    let program: *mut ast.ASTNode = parser.parse_program(&mut p);

    if p.had_error {
        print.eprintln("Compilation failed: parse errors.");
        return 1;
    }

    // =========================================================================
    // Phase 3: Semantic Analysis
    // =========================================================================
    let errors: usize = sema.analyze(program);

    if errors > 0 {
        print.eprint("Compilation failed: ");
        print.print_u64(cast(u64, errors));
        print.eprintln(" semantic error(s).");
        return 1;
    }

    // =========================================================================
    // Phase 4: Code Generation
    // =========================================================================
    if !codegen.generate(program) {
        print.eprintln("Compilation failed: code generation error.");
        return 1;
    }

    // =========================================================================
    // Phase 5: Write Object File
    // =========================================================================
    let result: i32 = elf.write_tobj(
        output_path,
        codegen.get_code(), codegen.get_code_size(),
        codegen.get_data(), codegen.get_data_size(),
        codegen.get_bss_size(),
        cast(*u8, codegen.get_symbols()), codegen.get_symbol_count(),
        cast(*u8, codegen.get_relocs()), codegen.get_reloc_count()
    );

    if result != 0 {
        print.eprintln("Error: failed to write output file.");
        return 1;
    }

    print.print("  → ");
    print.println(output_path);
    return 0;
}
