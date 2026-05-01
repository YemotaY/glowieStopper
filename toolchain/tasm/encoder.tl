// =============================================================================
// glowieStopper Assembler (tasm) — Instruction Encoder
// =============================================================================
// Encodes x86_64 instructions into machine code bytes.
// Handles REX prefixes, ModR/M, SIB, and displacement encoding.
// =============================================================================

module toolchain.tasm.encoder;

import toolchain.tasm.lexer;
import lib.core.string;
import lib.core.mem;

// =============================================================================
// Register Encoding
// =============================================================================
const REG_RAX: u8 = 0;  const REG_RCX: u8 = 1;  const REG_RDX: u8 = 2;
const REG_RBX: u8 = 3;  const REG_RSP: u8 = 4;  const REG_RBP: u8 = 5;
const REG_RSI: u8 = 6;  const REG_RDI: u8 = 7;
const REG_R8:  u8 = 8;  const REG_R9:  u8 = 9;  const REG_R10: u8 = 10;
const REG_R11: u8 = 11; const REG_R12: u8 = 12; const REG_R13: u8 = 13;
const REG_R14: u8 = 14; const REG_R15: u8 = 15;

struct RegInfo {
    code:  u8,     // 3-bit register code
    size:  u8,     // 1=8bit, 2=16bit, 4=32bit, 8=64bit
    ext:   bool,   // Needs REX.B or REX.R (r8-r15)
}

fn reg_lookup(name: *u8) -> RegInfo {
    let mut info: RegInfo = RegInfo { code: 0, size: 8, ext: false };

    // 64-bit
    if string.equal(name, "rax") { info.code = 0; info.size = 8; }
    else if string.equal(name, "rcx") { info.code = 1; info.size = 8; }
    else if string.equal(name, "rdx") { info.code = 2; info.size = 8; }
    else if string.equal(name, "rbx") { info.code = 3; info.size = 8; }
    else if string.equal(name, "rsp") { info.code = 4; info.size = 8; }
    else if string.equal(name, "rbp") { info.code = 5; info.size = 8; }
    else if string.equal(name, "rsi") { info.code = 6; info.size = 8; }
    else if string.equal(name, "rdi") { info.code = 7; info.size = 8; }
    else if string.equal(name, "r8")  { info.code = 0; info.size = 8; info.ext = true; }
    else if string.equal(name, "r9")  { info.code = 1; info.size = 8; info.ext = true; }
    else if string.equal(name, "r10") { info.code = 2; info.size = 8; info.ext = true; }
    else if string.equal(name, "r11") { info.code = 3; info.size = 8; info.ext = true; }
    else if string.equal(name, "r12") { info.code = 4; info.size = 8; info.ext = true; }
    else if string.equal(name, "r13") { info.code = 5; info.size = 8; info.ext = true; }
    else if string.equal(name, "r14") { info.code = 6; info.size = 8; info.ext = true; }
    else if string.equal(name, "r15") { info.code = 7; info.size = 8; info.ext = true; }
    // 32-bit
    else if string.equal(name, "eax") { info.code = 0; info.size = 4; }
    else if string.equal(name, "ecx") { info.code = 1; info.size = 4; }
    else if string.equal(name, "edx") { info.code = 2; info.size = 4; }
    else if string.equal(name, "ebx") { info.code = 3; info.size = 4; }
    else if string.equal(name, "esi") { info.code = 6; info.size = 4; }
    else if string.equal(name, "edi") { info.code = 7; info.size = 4; }
    // 8-bit
    else if string.equal(name, "al") { info.code = 0; info.size = 1; }
    else if string.equal(name, "cl") { info.code = 1; info.size = 1; }
    else if string.equal(name, "dl") { info.code = 2; info.size = 1; }
    else if string.equal(name, "bl") { info.code = 3; info.size = 1; }

    return info;
}

// =============================================================================
// REX Prefix
// =============================================================================
fn make_rex(w: bool, r: bool, x: bool, b: bool) -> u8 {
    let mut rex: u8 = 0x40;
    if w { rex = rex | 0x08; }  // 64-bit operand
    if r { rex = rex | 0x04; }  // Extension of ModR/M reg
    if x { rex = rex | 0x02; }  // Extension of SIB index
    if b { rex = rex | 0x01; }  // Extension of ModR/M rm or SIB base
    return rex;
}

// =============================================================================
// ModR/M Byte
// =============================================================================
fn make_modrm(mod: u8, reg: u8, rm: u8) -> u8 {
    return (mod << 6) | ((reg & 0x07) << 3) | (rm & 0x07);
}

// =============================================================================
// Encode Instruction
// =============================================================================
// Returns number of bytes emitted. Writes to code buffer.
pub fn encode(mnemonic: *u8, tokens: *lexer.TokenList, start_idx: usize,
              code: *mut u8, code_size: *mut usize) -> usize {
    let initial_size: usize = code_size.*.*;
    let mut idx: usize = start_idx + 1;  // Skip instruction token

    // Collect operands
    let mut op1_type: u8 = 0;    // 0=none, 1=reg, 2=imm, 3=mem, 4=symbol
    let mut op2_type: u8 = 0;
    let mut op1_reg: RegInfo;
    let mut op2_reg: RegInfo;
    let mut imm_val: u64 = 0;
    let mut sym_name: [u8; 64];

    // Parse operand 1
    if idx < tokens.*.count && tokens.*.tokens[idx].type != lexer.TOK_NEWLINE &&
       tokens.*.tokens[idx].type != lexer.TOK_EOF {
        if tokens.*.tokens[idx].type == lexer.TOK_REGISTER {
            op1_type = 1;
            op1_reg = reg_lookup(&tokens.*.tokens[idx].text[0]);
        } else if tokens.*.tokens[idx].type == lexer.TOK_NUMBER {
            op1_type = 2;
            imm_val = tokens.*.tokens[idx].value;
        } else if tokens.*.tokens[idx].type == lexer.TOK_SYMBOL {
            op1_type = 4;
            string.copy_n(&mut sym_name[0], &tokens.*.tokens[idx].text[0], 63);
        }
        idx = idx + 1;
    }

    // Skip comma
    if idx < tokens.*.count && tokens.*.tokens[idx].type == lexer.TOK_COMMA {
        idx = idx + 1;
    }

    // Parse operand 2
    if idx < tokens.*.count && tokens.*.tokens[idx].type != lexer.TOK_NEWLINE &&
       tokens.*.tokens[idx].type != lexer.TOK_EOF {
        if tokens.*.tokens[idx].type == lexer.TOK_REGISTER {
            op2_type = 1;
            op2_reg = reg_lookup(&tokens.*.tokens[idx].text[0]);
        } else if tokens.*.tokens[idx].type == lexer.TOK_NUMBER {
            op2_type = 2;
            imm_val = tokens.*.tokens[idx].value;
        } else if tokens.*.tokens[idx].type == lexer.TOK_SYMBOL {
            op2_type = 4;
            string.copy_n(&mut sym_name[0], &tokens.*.tokens[idx].text[0], 63);
        }
    }

    // --- Encode by mnemonic ---
    let pos: usize = code_size.*.*;

    if string.equal(mnemonic, "nop") {
        emit(code, code_size, 0x90);
    }
    else if string.equal(mnemonic, "ret") {
        emit(code, code_size, 0xC3);
    }
    else if string.equal(mnemonic, "hlt") {
        emit(code, code_size, 0xF4);
    }
    else if string.equal(mnemonic, "cli") {
        emit(code, code_size, 0xFA);
    }
    else if string.equal(mnemonic, "sti") {
        emit(code, code_size, 0xFB);
    }
    else if string.equal(mnemonic, "syscall") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x05);
    }
    else if string.equal(mnemonic, "iretq") {
        emit(code, code_size, 0x48);  // REX.W
        emit(code, code_size, 0xCF);
    }
    else if string.equal(mnemonic, "push") && op1_type == 1 {
        if op1_reg.size == 8 {
            if op1_reg.ext {
                emit(code, code_size, make_rex(false, false, false, true));
            }
            emit(code, code_size, 0x50 + op1_reg.code);
        }
    }
    else if string.equal(mnemonic, "pop") && op1_type == 1 {
        if op1_reg.size == 8 {
            if op1_reg.ext {
                emit(code, code_size, make_rex(false, false, false, true));
            }
            emit(code, code_size, 0x58 + op1_reg.code);
        }
    }
    else if string.equal(mnemonic, "mov") && op1_type == 1 && op2_type == 2 {
        // mov reg, imm
        if op1_reg.size == 8 {
            emit(code, code_size, make_rex(true, false, false, op1_reg.ext));
            emit(code, code_size, 0xB8 + op1_reg.code);
            emit_u64(code, code_size, imm_val);
        } else if op1_reg.size == 4 {
            emit(code, code_size, 0xB8 + op1_reg.code);
            emit_u32(code, code_size, cast(u32, imm_val));
        } else if op1_reg.size == 1 {
            emit(code, code_size, 0xB0 + op1_reg.code);
            emit(code, code_size, cast(u8, imm_val));
        }
    }
    else if string.equal(mnemonic, "mov") && op1_type == 1 && op2_type == 1 {
        // mov reg, reg
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x89);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "add") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x01);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "sub") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x29);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "xor") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x31);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "and") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x21);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "or") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x09);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "cmp") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x39);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "cmp") && op1_type == 1 && op2_type == 2 {
        // cmp reg, imm32
        emit(code, code_size, make_rex(op1_reg.size == 8, false, false, op1_reg.ext));
        emit(code, code_size, 0x81);
        emit(code, code_size, make_modrm(3, 7, op1_reg.code));
        emit_u32(code, code_size, cast(u32, imm_val));
    }
    else if string.equal(mnemonic, "test") && op1_type == 1 && op2_type == 1 {
        emit(code, code_size, make_rex(op1_reg.size == 8, op2_reg.ext, false, op1_reg.ext));
        emit(code, code_size, 0x85);
        emit(code, code_size, make_modrm(3, op2_reg.code, op1_reg.code));
    }
    else if string.equal(mnemonic, "int") && op1_type == 2 {
        emit(code, code_size, 0xCD);
        emit(code, code_size, cast(u8, imm_val));
    }
    else if string.equal(mnemonic, "call") {
        // call rel32 (placeholder, needs relocation)
        emit(code, code_size, 0xE8);
        emit_u32(code, code_size, 0);  // Placeholder
    }
    else if string.equal(mnemonic, "jmp") {
        emit(code, code_size, 0xE9);
        emit_u32(code, code_size, 0);  // Placeholder
    }
    else if string.equal(mnemonic, "je") || string.equal(mnemonic, "jz") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x84);
        emit_u32(code, code_size, 0);
    }
    else if string.equal(mnemonic, "jne") || string.equal(mnemonic, "jnz") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x85);
        emit_u32(code, code_size, 0);
    }
    else if string.equal(mnemonic, "jl") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x8C);
        emit_u32(code, code_size, 0);
    }
    else if string.equal(mnemonic, "jle") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x8E);
        emit_u32(code, code_size, 0);
    }
    else if string.equal(mnemonic, "jg") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x8F);
        emit_u32(code, code_size, 0);
    }
    else if string.equal(mnemonic, "jge") {
        emit(code, code_size, 0x0F);
        emit(code, code_size, 0x8D);
        emit_u32(code, code_size, 0);
    }
    else {
        return 0;  // Unhandled instruction
    }

    return code_size.*.* - initial_size;
}

// =============================================================================
// Size Estimation (Pass 1)
// =============================================================================
pub fn estimate_size(mnemonic: *u8, tokens: *lexer.TokenList, idx: usize) -> usize {
    // Conservative overestimate for pass 1 — exact size computed in pass 2
    if string.equal(mnemonic, "nop") || string.equal(mnemonic, "ret") ||
       string.equal(mnemonic, "hlt") || string.equal(mnemonic, "cli") ||
       string.equal(mnemonic, "sti") {
        return 1;
    }
    if string.equal(mnemonic, "syscall") || string.equal(mnemonic, "iretq") {
        return 2;
    }
    if string.equal(mnemonic, "push") || string.equal(mnemonic, "pop") {
        return 2;  // Including potential REX
    }
    if string.equal(mnemonic, "int") {
        return 2;
    }
    if string.equal(mnemonic, "mov") {
        return 10;  // mov r64, imm64 is the largest
    }
    if string.equal(mnemonic, "call") || string.equal(mnemonic, "jmp") {
        return 5;
    }
    if string.starts_with(mnemonic, "j") {
        return 6;  // 0F 8x + rel32
    }
    // Default: REX + opcode + modrm + imm32 = 8
    return 8;
}

// =============================================================================
// Emit Helpers
// =============================================================================
fn emit(code: *mut u8, size: *mut usize, byte: u8) -> void {
    (code + size.*.*).* = byte;
    size.*.* = size.*.* + 1;
}

fn emit_u16(code: *mut u8, size: *mut usize, val: u16) -> void {
    emit(code, size, cast(u8, val & 0xFF));
    emit(code, size, cast(u8, (val >> 8) & 0xFF));
}

fn emit_u32(code: *mut u8, size: *mut usize, val: u32) -> void {
    emit(code, size, cast(u8, val & 0xFF));
    emit(code, size, cast(u8, (val >> 8) & 0xFF));
    emit(code, size, cast(u8, (val >> 16) & 0xFF));
    emit(code, size, cast(u8, (val >> 24) & 0xFF));
}

fn emit_u64(code: *mut u8, size: *mut usize, val: u64) -> void {
    emit_u32(code, size, cast(u32, val & 0xFFFFFFFF));
    emit_u32(code, size, cast(u32, (val >> 32) & 0xFFFFFFFF));
}
