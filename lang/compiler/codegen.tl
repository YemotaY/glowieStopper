// =============================================================================
// tLang Compiler (tlc) — Code Generator
// =============================================================================
// Walks the AST and emits x86_64 machine code into a tObj.
// Uses a simple stack-based approach: expressions push to stack,
// statements pop and operate.
// =============================================================================

module lang.compiler.codegen;

import lang.compiler.ast;
import lang.compiler.sema;
import lib.core.string;
import lib.core.mem;
import lib.io.print;

// =============================================================================
// Code Buffer
// =============================================================================
const MAX_CODE: usize = 1048576;  // 1MB
const MAX_DATA: usize = 524288;   // 512KB

let mut code:      [u8; 1048576];
let mut code_pos:  usize = 0;

let mut data:      [u8; 524288];
let mut data_pos:  usize = 0;

let mut bss_size:  usize = 0;

// =============================================================================
// String Constants Table
// =============================================================================
const MAX_STRINGS: usize = 4096;
struct StringConst {
    data_offset: u32,
    len:         u32,
}
let mut strings:      [StringConst; 4096];
let mut string_count: usize = 0;

// =============================================================================
// Relocations
// =============================================================================
const MAX_RELOCS: usize = 8192;
struct CodeReloc {
    code_offset:  u32,
    symbol_name:  [u8; 64],
    type:         u8,    // 0=abs64, 1=rel32
}
let mut relocs:      [CodeReloc; 8192];
let mut reloc_count: usize = 0;

// =============================================================================
// Local Variable Tracking
// =============================================================================
const MAX_LOCALS: usize = 256;
struct LocalVar {
    name:   [u8; 64],
    offset: i32,    // RBP offset (negative)
    size:   usize,
}

let mut locals:      [LocalVar; 256];
let mut local_count: usize = 0;
let mut stack_depth: i32 = 0;

// =============================================================================
// Symbol Export Table (for linker)
// =============================================================================
const MAX_SYMBOLS: usize = 4096;
pub struct SymbolDef {
    name:        [u8; 64],
    code_offset: u32,
    is_pub:      bool,
}
let mut symbols:      [SymbolDef; 4096];
let mut symbol_count: usize = 0;

// =============================================================================
// Global Variable Table
// =============================================================================
const MAX_GLOBALS: usize = 1024;
struct GlobalVar {
    name:       [u8; 64],
    bss_offset: u32,
    size:       usize,
}
let mut globals:      [GlobalVar; 1024];
let mut global_count: usize = 0;

// =============================================================================
// Label Counter (for unique jump targets)
// =============================================================================
let mut label_counter: u32 = 0;

fn next_label() -> u32 {
    let l: u32 = label_counter;
    label_counter = label_counter + 1;
    return l;
}

// =============================================================================
// Emit Helpers
// =============================================================================
fn emit(b: u8) -> void {
    if code_pos < MAX_CODE {
        code[code_pos] = b;
        code_pos = code_pos + 1;
    }
}

fn emit_u32(v: u32) -> void {
    emit(cast(u8, v & 0xFF));
    emit(cast(u8, (v >> 8) & 0xFF));
    emit(cast(u8, (v >> 16) & 0xFF));
    emit(cast(u8, (v >> 24) & 0xFF));
}

fn emit_u64(v: u64) -> void {
    emit_u32(cast(u32, v & 0xFFFFFFFF));
    emit_u32(cast(u32, (v >> 32) & 0xFFFFFFFF));
}

fn emit_i32(v: i32) -> void {
    emit_u32(cast(u32, v));
}

fn emit_rex_w() -> void { emit(0x48); }

// =============================================================================
// Public API
// =============================================================================
pub fn generate(program: *mut ast.ASTNode) -> bool {
    code_pos = 0;
    data_pos = 0;
    bss_size = 0;
    string_count = 0;
    reloc_count = 0;
    symbol_count = 0;
    global_count = 0;
    label_counter = 0;

    let mut child: *mut ast.ASTNode = program.*.children;
    while child != null {
        gen_top_level(child);
        child = child.*.next;
    }

    return true;
}

pub fn get_code() -> *u8 { return &code[0]; }
pub fn get_code_size() -> usize { return code_pos; }
pub fn get_data() -> *u8 { return &data[0]; }
pub fn get_data_size() -> usize { return data_pos; }
pub fn get_bss_size() -> usize { return bss_size; }
pub fn get_symbols() -> *SymbolDef { return &symbols[0]; }
pub fn get_symbol_count() -> usize { return symbol_count; }
pub fn get_relocs() -> *CodeReloc { return &relocs[0]; }
pub fn get_reloc_count() -> usize { return reloc_count; }

// =============================================================================
// Top-Level Generation
// =============================================================================
fn gen_top_level(node: *mut ast.ASTNode) -> void {
    switch node.*.type {
        case ast.NODE_FUNCTION: { gen_function(node); }
        case ast.NODE_CONST:    { /* Compile-time constant — no code */ }
        case ast.NODE_LET:      { gen_global_var(node); }
        case ast.NODE_STRUCT_DEF: { /* Type info only */ }
        case ast.NODE_ENUM_DEF:   { /* Type info only */ }
        case ast.NODE_IMPL:       { gen_impl(node); }
    }
}

// =============================================================================
// Function Generation
// =============================================================================
fn gen_function(node: *mut ast.ASTNode) -> void {
    local_count = 0;
    stack_depth = 0;

    // Record symbol for linker
    if symbol_count < MAX_SYMBOLS {
        string.copy_n(&mut symbols[symbol_count].name[0], &node.*.name[0], 63);
        symbols[symbol_count].code_offset = cast(u32, code_pos);
        symbols[symbol_count].is_pub = node.*.is_pub;
        symbol_count = symbol_count + 1;
    }

    // Function prologue
    emit(0x55);            // push rbp
    emit_rex_w();
    emit(0x89); emit(0xE5); // mov rbp, rsp

    // Allocate space for locals (placeholder — patch after body)
    let sub_rsp_pos: usize = code_pos;
    emit_rex_w();
    emit(0x81); emit(0xEC); // sub rsp, imm32
    emit_u32(0);             // Placeholder

    // Register parameters as locals (System V AMD64: rdi,rsi,rdx,rcx,r8,r9)
    let mut param: *mut ast.ASTNode = node.*.params;
    let mut param_idx: usize = 0;
    while param != null && param_idx < 6 {
        stack_depth = stack_depth + 8;
        add_local(&param.*.name[0], -stack_depth, 8);

        // Store parameter register to stack
        // rdi=0x07, rsi=0x06, rdx=0x02, rcx=0x01 use REX.W (0x48)
        // r8=0x00, r9=0x01 use REX.W+REX.B (0x4C)
        if param_idx < 4 {
            let preg4: [u8; 4] = [0x07, 0x06, 0x02, 0x01];
            emit_rex_w();
            emit(0x89);
            emit_modrm_rbp(preg4[param_idx], -stack_depth);
        } else {
            let preg2: [u8; 2] = [0x00, 0x01]; // r8, r9 (low 3 bits)
            emit(0x4C); // REX.W + REX.R
            emit(0x89);
            emit_modrm_rbp(preg2[param_idx - 4], -stack_depth);
        }

        param = param.*.next;
        param_idx = param_idx + 1;
    }

    // Generate body
    gen_node(node.*.body);

    // Patch stack frame size (align to 16)
    let frame_size: u32 = cast(u32, (stack_depth + 15) & ~15);
    code[sub_rsp_pos + 3] = cast(u8, frame_size & 0xFF);
    code[sub_rsp_pos + 4] = cast(u8, (frame_size >> 8) & 0xFF);
    code[sub_rsp_pos + 5] = cast(u8, (frame_size >> 16) & 0xFF);
    code[sub_rsp_pos + 6] = cast(u8, (frame_size >> 24) & 0xFF);

    // Function epilogue (implicit return)
    emit_rex_w();
    emit(0x89); emit(0xEC); // mov rsp, rbp
    emit(0x5D);              // pop rbp
    emit(0xC3);              // ret
}

fn gen_impl(node: *mut ast.ASTNode) -> void {
    let mut method: *mut ast.ASTNode = node.*.children;
    while method != null {
        gen_function(method);
        method = method.*.next;
    }
}

// =============================================================================
// Statement Generation
// =============================================================================
fn gen_node(node: *mut ast.ASTNode) -> void {
    if node == null { return; }

    switch node.*.type {
        case ast.NODE_BLOCK: {
            let mut child: *mut ast.ASTNode = node.*.children;
            while child != null {
                gen_node(child);
                child = child.*.next;
            }
        }

        case ast.NODE_LET: {
            let size: usize = ast.type_size(&node.*.type_info);
            let alloc_size: usize = if size < 8 { 8 } else { size };
            stack_depth = stack_depth + cast(i32, alloc_size);
            add_local(&node.*.name[0], -stack_depth, alloc_size);

            if node.*.right != null {
                gen_expr(node.*.right);
                // RAX has value, store to local
                let local: *LocalVar = find_local(&node.*.name[0]);
                if local != null {
                    emit_rex_w();
                    emit(0x89);
                    emit_modrm_rbp(0, local.*.offset);
                }
            }
        }

        case ast.NODE_ASSIGN: {
            // Evaluate RHS first → RAX
            gen_expr(node.*.right);
            emit(0x50);  // push rax (save value)

            // Store to target
            if node.*.left != null {
                if node.*.left.*.type == ast.NODE_IDENT {
                    // Simple variable assignment
                    emit(0x58);  // pop rax
                    let local: *LocalVar = find_local(&node.*.left.*.name[0]);
                    if local != null {
                        emit_rex_w(); emit(0x89);
                        emit_modrm_rbp(0, local.*.offset);
                    } else {
                        // Global variable
                        let gvar: *GlobalVar = find_global(&node.*.left.*.name[0]);
                        if gvar != null {
                            // mov [rip+reloc], rax — needs relocation
                            add_reloc(code_pos + 3, &node.*.left.*.name[0], 0);
                            emit_rex_w(); emit(0xA3);
                            emit_u64(0);
                        }
                    }
                } else if node.*.left.*.type == ast.NODE_DEREF {
                    // *ptr = value: get ptr addr → rcx, pop value → rax, mov [rcx], rax
                    gen_expr(node.*.left.*.left);
                    emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (address)
                    emit(0x58);  // pop rax (value)
                    emit_rex_w(); emit(0x89); emit(0x01); // mov [rcx], rax
                } else if node.*.left.*.type == ast.NODE_FIELD_ACCESS {
                    // struct.field = value
                    gen_lvalue_addr(node.*.left);
                    emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (addr)
                    emit(0x58);  // pop rax (value)
                    emit_rex_w(); emit(0x89); emit(0x01); // mov [rcx], rax
                } else if node.*.left.*.type == ast.NODE_INDEX {
                    // arr[idx] = value
                    gen_lvalue_addr(node.*.left);
                    emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (addr)
                    emit(0x58);  // pop rax (value)
                    emit_rex_w(); emit(0x89); emit(0x01); // mov [rcx], rax
                } else {
                    emit(0x58);  // pop rax (discard)
                }
            } else {
                emit(0x58);  // pop rax (discard)
            }
        }

        case ast.NODE_RETURN: {
            if node.*.left != null {
                gen_expr(node.*.left);  // Result in RAX
            }
            // Epilogue
            emit_rex_w();
            emit(0x89); emit(0xEC); // mov rsp, rbp
            emit(0x5D);              // pop rbp
            emit(0xC3);              // ret
        }

        case ast.NODE_IF: {
            gen_expr(node.*.condition);
            // test rax, rax
            emit_rex_w(); emit(0x85); emit(0xC0);
            // je else_branch
            emit(0x0F); emit(0x84);
            let patch_else: usize = code_pos;
            emit_u32(0);

            gen_node(node.*.body);

            if node.*.else_body != null {
                // jmp end
                emit(0xE9);
                let patch_end: usize = code_pos;
                emit_u32(0);

                // Patch else jump
                patch_rel32(patch_else, code_pos);

                gen_node(node.*.else_body);

                // Patch end jump
                patch_rel32(patch_end, code_pos);
            } else {
                patch_rel32(patch_else, code_pos);
            }
        }

        case ast.NODE_WHILE: {
            let loop_start: usize = code_pos;

            gen_expr(node.*.condition);
            emit_rex_w(); emit(0x85); emit(0xC0); // test rax, rax
            emit(0x0F); emit(0x84);                // je end
            let patch_end: usize = code_pos;
            emit_u32(0);

            gen_node(node.*.body);

            // jmp loop_start
            emit(0xE9);
            let offset: i32 = cast(i32, loop_start) - cast(i32, code_pos + 4);
            emit_i32(offset);

            patch_rel32(patch_end, code_pos);
        }

        case ast.NODE_FOR: {
            // Initialize iterator
            gen_expr(node.*.left);
            stack_depth = stack_depth + 8;
            let iter_offset: i32 = -stack_depth;
            add_local(&node.*.name[0], iter_offset, 8);
            emit_rex_w(); emit(0x89);
            emit_modrm_rbp(0, iter_offset);

            // Loop start
            let loop_start: usize = code_pos;

            // Load iterator, compare to end
            emit_rex_w(); emit(0x8B);
            emit_modrm_rbp(0, iter_offset);
            // Push RAX, gen end expr, cmp
            emit(0x50);  // push rax
            gen_expr(node.*.right);
            emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax
            emit(0x58);  // pop rax
            emit_rex_w(); emit(0x39); emit(0xC8); // cmp rax, rcx
            emit(0x0F); emit(0x8D);                // jge end
            let patch_end: usize = code_pos;
            emit_u32(0);

            gen_node(node.*.body);

            // Increment iterator
            emit_rex_w(); emit(0x8B);
            emit_modrm_rbp(0, iter_offset);
            emit_rex_w(); emit(0xFF); emit(0xC0); // inc rax
            emit_rex_w(); emit(0x89);
            emit_modrm_rbp(0, iter_offset);

            // jmp start
            emit(0xE9);
            let back: i32 = cast(i32, loop_start) - cast(i32, code_pos + 4);
            emit_i32(back);

            patch_rel32(patch_end, code_pos);
        }

        case ast.NODE_CALL: {
            gen_expr(node);
        }

        case ast.NODE_SWITCH: {
            // Evaluate switch expression → push on stack
            gen_expr(node.*.condition);
            emit(0x50);  // push rax (switch value)

            // Collect all case jump-out patch positions
            let mut end_patches: [usize; 256];
            let mut end_count: usize = 0;

            let mut default_body: *mut ast.ASTNode = null;
            let mut case_node: *mut ast.ASTNode = node.*.children;

            while case_node != null {
                if case_node.*.left != null {
                    // Numbered case: compare
                    emit(0x58);  // pop rax (switch value)
                    emit(0x50);  // push rax (keep for next case)
                    gen_expr(case_node.*.left);
                    emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (case value)
                    emit(0x58);  // pop rax (switch value)
                    emit(0x50);  // push rax (keep again)
                    emit_rex_w(); emit(0x39); emit(0xC8); // cmp rax, rcx
                    emit(0x0F); emit(0x85);                // jne skip_case
                    let skip_case: usize = code_pos;
                    emit_u32(0);

                    gen_node(case_node.*.body);

                    // Jump to end of switch
                    emit(0xE9);
                    if end_count < 256 {
                        end_patches[end_count] = code_pos;
                        end_count = end_count + 1;
                    }
                    emit_u32(0);

                    // Patch skip
                    patch_rel32(skip_case, code_pos);
                } else {
                    // Default case — defer to after all other cases
                    default_body = case_node.*.body;
                }
                case_node = case_node.*.next;
            }

            // Generate default case if any
            if default_body != null {
                gen_node(default_body);
            }

            // Pop the switch value
            emit(0x58); // pop rax (cleanup)

            // Patch all end jumps
            let mut ei: usize = 0;
            while ei < end_count {
                patch_rel32(end_patches[ei], code_pos);
                ei = ei + 1;
            }
        }

        case ast.NODE_BREAK: {
            // Break out of loop — needs loop context tracking
            // For now emit a placeholder nop; full break/continue requires
            // tracking the current loop's patch positions.
        }

        case ast.NODE_CONTINUE: {
            // Continue loop — needs loop context tracking
        }

        default: {
            gen_expr(node);
        }
    }
}

// =============================================================================
// Expression Generation (result in RAX)
// =============================================================================
fn gen_expr(node: *mut ast.ASTNode) -> void {
    if node == null { return; }

    switch node.*.type {
        case ast.NODE_INT_LIT: {
            // mov rax, imm64
            emit_rex_w();
            emit(0xB8);
            emit_u64(node.*.int_val);
        }

        case ast.NODE_BOOL_LIT: {
            emit_rex_w(); emit(0xB8);
            emit_u64(if node.*.bool_val { 1 } else { 0 });
        }

        case ast.NODE_STR_LIT: {
            // Store string in data section, load address
            let off: u32 = add_string_const(&node.*.str_val[0]);
            emit_rex_w(); emit(0xB8);
            emit_u64(cast(u64, off)); // Placeholder, needs reloc
        }

        case ast.NODE_IDENT: {
            let local: *LocalVar = find_local(&node.*.name[0]);
            if local != null {
                emit_rex_w(); emit(0x8B);
                emit_modrm_rbp(0, local.*.offset);
            } else {
                // Try global variable
                let gvar: *GlobalVar = find_global(&node.*.name[0]);
                if gvar != null {
                    // Load from absolute address via relocation
                    add_reloc(code_pos + 2, &node.*.name[0], 0);
                    emit_rex_w(); emit(0xA1);
                    emit_u64(0);
                }
            }
        }

        case ast.NODE_BINARY_OP: {
            // Gen left → push → gen right → pop left to RCX → op
            gen_expr(node.*.left);
            emit(0x50);  // push rax
            gen_expr(node.*.right);
            emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (right)
            emit(0x58);  // pop rax (left)

            switch node.*.op {
                case ast.OP_ADD: { emit_rex_w(); emit(0x01); emit(0xC8); } // add rax, rcx
                case ast.OP_SUB: { emit_rex_w(); emit(0x29); emit(0xC8); } // sub rax, rcx
                case ast.OP_AND: { emit_rex_w(); emit(0x21); emit(0xC8); } // and rax, rcx
                case ast.OP_OR:  { emit_rex_w(); emit(0x09); emit(0xC8); } // or rax, rcx
                case ast.OP_XOR: { emit_rex_w(); emit(0x31); emit(0xC8); } // xor rax, rcx
                case ast.OP_MUL: {
                    emit_rex_w(); emit(0x0F); emit(0xAF); emit(0xC1); // imul rax, rcx
                }
                case ast.OP_DIV: {
                    // Signed division: cqo; idiv rcx → quotient in rax
                    emit_rex_w(); emit(0x99);              // cqo (sign-extend rax → rdx:rax)
                    emit_rex_w(); emit(0xF7); emit(0xF9);  // idiv rcx
                }
                case ast.OP_MOD: {
                    // Signed modulo: cqo; idiv rcx → remainder in rdx
                    emit_rex_w(); emit(0x99);              // cqo
                    emit_rex_w(); emit(0xF7); emit(0xF9);  // idiv rcx
                    emit_rex_w(); emit(0x89); emit(0xD0);  // mov rax, rdx (remainder)
                }
                case ast.OP_SHL: {
                    // shl rax, cl (shift amount already in rcx)
                    emit_rex_w(); emit(0xD3); emit(0xE0);  // shl rax, cl
                }
                case ast.OP_SHR: {
                    // shr rax, cl (logical shift right)
                    emit_rex_w(); emit(0xD3); emit(0xE8);  // shr rax, cl
                }
                case ast.OP_LAND: {
                    // Short-circuit: if left is 0, result is 0 (don't eval right)
                    // Left is already in rax, right in rcx
                    // Both already evaluated here (no short-circuit in this form)
                    // Convert both to bool, then AND
                    emit_rex_w(); emit(0x85); emit(0xC0);  // test rax, rax
                    emit(0x0F); emit(0x95); emit(0xC0);    // setne al
                    emit_rex_w(); emit(0x85); emit(0xC9);  // test rcx, rcx
                    emit(0x0F); emit(0x95); emit(0xC1);    // setne cl
                    emit(0x20); emit(0xC8);                 // and al, cl
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0); // movzx rax, al
                }
                case ast.OP_LOR: {
                    // Convert both to bool, then OR
                    emit_rex_w(); emit(0x85); emit(0xC0);  // test rax, rax
                    emit(0x0F); emit(0x95); emit(0xC0);    // setne al
                    emit_rex_w(); emit(0x85); emit(0xC9);  // test rcx, rcx
                    emit(0x0F); emit(0x95); emit(0xC1);    // setne cl
                    emit(0x08); emit(0xC8);                 // or al, cl
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0); // movzx rax, al
                }
                case ast.OP_EQ: {
                    emit_rex_w(); emit(0x39); emit(0xC8); // cmp rax, rcx
                    emit(0x0F); emit(0x94); emit(0xC0);   // sete al
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0); // movzx rax, al
                }
                case ast.OP_NE: {
                    emit_rex_w(); emit(0x39); emit(0xC8);
                    emit(0x0F); emit(0x95); emit(0xC0);
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
                case ast.OP_LT: {
                    emit_rex_w(); emit(0x39); emit(0xC8);
                    emit(0x0F); emit(0x9C); emit(0xC0);
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
                case ast.OP_LE: {
                    emit_rex_w(); emit(0x39); emit(0xC8);
                    emit(0x0F); emit(0x9E); emit(0xC0);
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
                case ast.OP_GT: {
                    emit_rex_w(); emit(0x39); emit(0xC8);
                    emit(0x0F); emit(0x9F); emit(0xC0);
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
                case ast.OP_GE: {
                    emit_rex_w(); emit(0x39); emit(0xC8);
                    emit(0x0F); emit(0x9D); emit(0xC0);
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
            }
        }

        case ast.NODE_UNARY_OP: {
            gen_expr(node.*.left);
            switch node.*.op {
                case ast.OP_NEG: {
                    emit_rex_w(); emit(0xF7); emit(0xD8); // neg rax
                }
                case ast.OP_NOT: {
                    emit_rex_w(); emit(0x85); emit(0xC0); // test rax,rax
                    emit(0x0F); emit(0x94); emit(0xC0);   // sete al
                    emit_rex_w(); emit(0x0F); emit(0xB6); emit(0xC0);
                }
                case ast.OP_BITNOT: {
                    emit_rex_w(); emit(0xF7); emit(0xD0); // not rax
                }
            }
        }

        case ast.NODE_CALL: {
            // Load arguments into registers (System V AMD64: rdi,rsi,rdx,rcx,r8,r9)
            let mut arg: *mut ast.ASTNode = node.*.children;
            let mut arg_idx: usize = 0;

            // Evaluate args and push (in order)
            while arg != null && arg_idx < 6 {
                gen_expr(arg);
                emit(0x50); // push rax
                arg = arg.*.next;
                arg_idx = arg_idx + 1;
            }

            // Pop into parameter registers (reverse order)
            let mut i: usize = arg_idx;
            while i > 0 {
                i = i - 1;
                emit(0x58); // pop rax
                // Move rax to the appropriate register
                if i == 0 {
                    emit_rex_w(); emit(0x89); emit(0xC7); // mov rdi, rax
                } else if i == 1 {
                    emit_rex_w(); emit(0x89); emit(0xC6); // mov rsi, rax
                } else if i == 2 {
                    emit_rex_w(); emit(0x89); emit(0xC2); // mov rdx, rax
                } else if i == 3 {
                    emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax
                } else if i == 4 {
                    emit(0x49); emit(0x89); emit(0xC0); // mov r8, rax
                } else if i == 5 {
                    emit(0x49); emit(0x89); emit(0xC1); // mov r9, rax
                }
            }

            // call target (rel32 — needs relocation)
            emit(0xE8);
            if node.*.left != null {
                add_reloc(code_pos, &node.*.left.*.name[0], 1);
            }
            emit_u32(0);
        }

        case ast.NODE_FIELD_ACCESS: {
            // Get the address of the struct field, then load
            gen_lvalue_addr(node);
            // Load from computed address
            emit_rex_w(); emit(0x8B); emit(0x00); // mov rax, [rax]
        }

        case ast.NODE_INDEX: {
            // array[index]
            // Get base address, then add index * element_size
            gen_lvalue_addr(node);
            // Load from computed address
            emit_rex_w(); emit(0x8B); emit(0x00); // mov rax, [rax]
        }

        case ast.NODE_ARRAY_LIT: {
            // Array literal: allocate stack space and fill
            // For now, only handle small arrays as stack-allocated
            let elem_count: u64 = node.*.type_info.array_size;
            let elem_size: usize = 8; // Default to 8 bytes per element
            let total: usize = cast(usize, elem_count) * elem_size;
            stack_depth = stack_depth + cast(i32, total);
            let base_off: i32 = -stack_depth;

            // Fill each element
            let mut child: *mut ast.ASTNode = node.*.children;
            let mut idx: usize = 0;
            while child != null {
                gen_expr(child);
                let off: i32 = base_off + cast(i32, idx * elem_size);
                emit_rex_w(); emit(0x89);
                emit_modrm_rbp(0, off);
                child = child.*.next;
                idx = idx + 1;
            }

            // Load address of array into rax
            emit_rex_w(); emit(0x8D);
            emit_modrm_rbp(0, base_off); // lea rax, [rbp+base_off]
        }

        case ast.NODE_STRUCT_LIT: {
            // Struct literal: allocate space, fill fields
            let sdef: *sema.StructDef = sema.lookup_struct(&node.*.type_info.name[0]);
            let total: usize = if sdef != null { sdef.*.total_size } else { 64 };
            let alloc: usize = if total < 8 { 8 } else { (total + 7) & ~7 };
            stack_depth = stack_depth + cast(i32, alloc);
            let base_off: i32 = -stack_depth;

            // Fill fields from children
            let mut child: *mut ast.ASTNode = node.*.children;
            let mut field_off: usize = 0;
            while child != null {
                gen_expr(child);
                let off: i32 = base_off + cast(i32, field_off);
                emit_rex_w(); emit(0x89);
                emit_modrm_rbp(0, off);
                field_off = field_off + 8;
                child = child.*.next;
            }

            // Load address into rax
            emit_rex_w(); emit(0x8D);
            emit_modrm_rbp(0, base_off);
        }

        case ast.NODE_CAST: {
            gen_expr(node.*.left);
            // RAX already has value, casts are mostly no-ops at code level
            // Truncation handled by register size
        }

        case ast.NODE_SIZEOF: {
            let size: usize = ast.type_size(&node.*.type_info);
            emit_rex_w(); emit(0xB8);
            emit_u64(cast(u64, size));
        }

        case ast.NODE_DEREF: {
            gen_expr(node.*.left);
            // mov rax, [rax]
            emit_rex_w(); emit(0x8B); emit(0x00);
        }

        case ast.NODE_ADDR_OF: {
            // Special case: address of local variable
            if node.*.left != null && node.*.left.*.type == ast.NODE_IDENT {
                let local: *LocalVar = find_local(&node.*.left.*.name[0]);
                if local != null {
                    // lea rax, [rbp + offset]
                    emit_rex_w(); emit(0x8D);
                    emit_modrm_rbp(0, local.*.offset);
                }
            }
        }
    }
}

// =============================================================================
// L-Value Address Generation (result: address in RAX)
// =============================================================================
fn gen_lvalue_addr(node: *mut ast.ASTNode) -> void {
    if node == null { return; }

    switch node.*.type {
        case ast.NODE_IDENT: {
            // Address of a local variable
            let local: *LocalVar = find_local(&node.*.name[0]);
            if local != null {
                // lea rax, [rbp + offset]
                emit_rex_w(); emit(0x8D);
                emit_modrm_rbp(0, local.*.offset);
            } else {
                // Global — load absolute address via relocation
                add_reloc(code_pos + 2, &node.*.name[0], 0);
                emit_rex_w(); emit(0xB8);
                emit_u64(0);
            }
        }

        case ast.NODE_DEREF: {
            // *ptr → address is the value of the inner expression
            gen_expr(node.*.left);
        }

        case ast.NODE_FIELD_ACCESS: {
            // struct.field → base address + field offset
            gen_lvalue_addr(node.*.left);
            // rax now has base address; add field offset
            let sdef: *sema.StructDef = null;
            if node.*.left != null {
                sdef = sema.lookup_struct(&node.*.left.*.type_info.name[0]);
            }
            if sdef != null {
                let field_off: usize = get_field_offset(sdef, &node.*.name[0]);
                if field_off > 0 {
                    // add rax, field_offset
                    emit_rex_w(); emit(0x05);  // add rax, imm32
                    emit_u32(cast(u32, field_off));
                }
            }
        }

        case ast.NODE_INDEX: {
            // array[index] → base + index * elem_size
            gen_lvalue_addr(node.*.left);
            emit(0x50);  // push rax (base address)
            gen_expr(node.*.right);
            // Multiply index by element size (default 8)
            let elem_size: usize = 8;
            if elem_size == 8 {
                emit_rex_w(); emit(0xC1); emit(0xE0); emit(0x03); // shl rax, 3
            }
            emit_rex_w(); emit(0x89); emit(0xC1); // mov rcx, rax (scaled index)
            emit(0x58);  // pop rax (base)
            emit_rex_w(); emit(0x01); emit(0xC8); // add rax, rcx
        }
    }
}

fn get_field_offset(sdef: *sema.StructDef, name: *u8) -> usize {
    let mut offset: usize = 0;
    let mut i: usize = 0;
    while i < sdef.*.field_count {
        if string.equal(&sdef.*.fields[i].name[0], name) {
            return offset;
        }
        offset = offset + ast.type_size(&sdef.*.fields[i].type);
        i = i + 1;
    }
    return 0;
}

// =============================================================================
// Local Variable Management
// =============================================================================
fn add_local(name: *u8, offset: i32, size: usize) -> void {
    if local_count >= MAX_LOCALS { return; }
    string.copy_n(&mut locals[local_count].name[0], name, 63);
    locals[local_count].offset = offset;
    locals[local_count].size = size;
    local_count = local_count + 1;
}

fn find_local(name: *u8) -> *LocalVar {
    let mut i: usize = local_count;
    while i > 0 {
        i = i - 1;
        if string.equal(&locals[i].name[0], name) {
            return &locals[i];
        }
    }
    return null;
}

fn emit_modrm_rbp(reg: u8, offset: i32) -> void {
    if offset >= -128 && offset <= 127 {
        emit((1 << 6) | ((reg & 7) << 3) | 5);  // ModRM: [rbp+disp8]
        emit(cast(u8, offset));
    } else {
        emit((2 << 6) | ((reg & 7) << 3) | 5);  // ModRM: [rbp+disp32]
        emit_i32(offset);
    }
}

fn patch_rel32(patch_pos: usize, target: usize) -> void {
    let offset: i32 = cast(i32, target) - cast(i32, patch_pos + 4);
    code[patch_pos]     = cast(u8, offset & 0xFF);
    code[patch_pos + 1] = cast(u8, (offset >> 8) & 0xFF);
    code[patch_pos + 2] = cast(u8, (offset >> 16) & 0xFF);
    code[patch_pos + 3] = cast(u8, (offset >> 24) & 0xFF);
}

fn add_string_const(s: *u8) -> u32 {
    let offset: u32 = cast(u32, data_pos);
    let len: usize = string.len(s);
    mem.copy(&mut data[data_pos], s, len + 1);  // Include NUL
    data_pos = data_pos + len + 1;

    if string_count < MAX_STRINGS {
        strings[string_count].data_offset = offset;
        strings[string_count].len = cast(u32, len);
        string_count = string_count + 1;
    }

    return offset;
}

fn add_reloc(offset: usize, name: *u8, type: u8) -> void {
    if reloc_count >= MAX_RELOCS { return; }
    relocs[reloc_count].code_offset = cast(u32, offset);
    string.copy_n(&mut relocs[reloc_count].symbol_name[0], name, 63);
    relocs[reloc_count].type = type;
    reloc_count = reloc_count + 1;
}

fn gen_global_var(node: *mut ast.ASTNode) -> void {
    // Global variables go into BSS or DATA
    let size: usize = ast.type_size(&node.*.type_info);
    let alloc: usize = if size < 8 { 8 } else { (size + 7) & ~7 };

    if global_count < MAX_GLOBALS {
        string.copy_n(&mut globals[global_count].name[0], &node.*.name[0], 63);
        globals[global_count].bss_offset = cast(u32, bss_size);
        globals[global_count].size = alloc;
        global_count = global_count + 1;
    }

    if node.*.right == null {
        bss_size = bss_size + alloc;
    } else {
        // Initialized global → data section
        // Evaluate constant expression at compile time (limited)
        if node.*.right.*.type == ast.NODE_INT_LIT {
            let off: usize = data_pos;
            emit_data_u64(node.*.right.*.int_val);
            // Update the global to point to data section
            if global_count > 0 {
                globals[global_count - 1].bss_offset = cast(u32, off);
            }
        } else {
            bss_size = bss_size + alloc;
        }
    }
}

fn emit_data_u64(v: u64) -> void {
    if data_pos + 8 <= MAX_DATA {
        data[data_pos]     = cast(u8, v & 0xFF);
        data[data_pos + 1] = cast(u8, (v >> 8) & 0xFF);
        data[data_pos + 2] = cast(u8, (v >> 16) & 0xFF);
        data[data_pos + 3] = cast(u8, (v >> 24) & 0xFF);
        data[data_pos + 4] = cast(u8, (v >> 32) & 0xFF);
        data[data_pos + 5] = cast(u8, (v >> 40) & 0xFF);
        data[data_pos + 6] = cast(u8, (v >> 48) & 0xFF);
        data[data_pos + 7] = cast(u8, (v >> 56) & 0xFF);
        data_pos = data_pos + 8;
    }
}

fn find_global(name: *u8) -> *GlobalVar {
    let mut i: usize = 0;
    while i < global_count {
        if string.equal(&globals[i].name[0], name) {
            return &globals[i];
        }
        i = i + 1;
    }
    return null;
}
