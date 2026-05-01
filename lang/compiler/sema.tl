// =============================================================================
// tLang Compiler (tlc) — Semantic Analysis
// =============================================================================
// Type checking, symbol resolution, and semantic validation.
// Runs after parsing, before code generation.
// =============================================================================

module lang.compiler.sema;

import lang.compiler.ast;
import lang.compiler.lexer;
import lib.core.string;
import lib.core.mem;
import lib.io.print;

// =============================================================================
// Symbol Table (nested scopes)
// =============================================================================
const MAX_SCOPE_SYMBOLS: usize = 512;
const MAX_SCOPE_DEPTH:   usize = 32;

struct SymbolEntry {
    name:     [u8; 64],
    type:     ast.TypeInfo,
    is_const: bool,
    is_func:  bool,
    offset:   i32,     // Stack offset (for locals) or global address
}

struct Scope {
    symbols: [SymbolEntry; 512],
    count:   usize,
    parent:  usize,    // Index of parent scope (0 = global)
}

let mut scopes:        [Scope; 32];
let mut scope_count:   usize = 0;
let mut current_scope: usize = 0;

// =============================================================================
// Struct Registry
// =============================================================================
const MAX_STRUCTS: usize = 256;

pub struct StructDef {
    name:        [u8; 64],
    fields:      [SymbolEntry; 32],
    field_count: usize,
    total_size:  usize,
}

let mut structs:      [StructDef; 256];
let mut struct_count: usize = 0;

// =============================================================================
// Diagnostics
// =============================================================================
let mut error_count: usize = 0;

fn error(line: u32, msg: *u8) -> void {
    print.eprint("Error [line ");
    print.print_u64(cast(u64, line));
    print.eprint("]: ");
    print.eprintln(msg);
    error_count = error_count + 1;
}

fn warning(line: u32, msg: *u8) -> void {
    print.eprint("Warning [line ");
    print.print_u64(cast(u64, line));
    print.eprint("]: ");
    print.eprintln(msg);
}

// =============================================================================
// Scope Management
// =============================================================================
fn push_scope() -> void {
    if scope_count >= MAX_SCOPE_DEPTH {
        print.eprintln("Error: scope nesting too deep");
        return;
    }
    let idx: usize = scope_count;
    scopes[idx].count = 0;
    scopes[idx].parent = current_scope;
    current_scope = idx;
    scope_count = scope_count + 1;
}

fn pop_scope() -> void {
    current_scope = scopes[current_scope].parent;
}

fn define_symbol(name: *u8, type: ast.TypeInfo, is_const: bool, is_func: bool) -> bool {
    let scope: *mut Scope = &mut scopes[current_scope];

    // Check for duplicate in current scope
    for i in 0..scope.*.count {
        if string.equal(&scope.*.symbols[i].name[0], name) {
            return false;  // Duplicate
        }
    }

    if scope.*.count >= MAX_SCOPE_SYMBOLS { return false; }

    let sym: *mut SymbolEntry = &mut scope.*.symbols[scope.*.count];
    string.copy_n(&mut sym.*.name[0], name, 63);
    sym.*.type = type;
    sym.*.is_const = is_const;
    sym.*.is_func = is_func;
    scope.*.count = scope.*.count + 1;

    return true;
}

fn resolve_symbol(name: *u8) -> *SymbolEntry {
    let mut s: usize = current_scope;

    while true {
        let scope: *Scope = &scopes[s];
        for i in 0..scope.*.count {
            if string.equal(&scope.*.symbols[i].name[0], name) {
                return &scope.*.symbols[i];
            }
        }
        if s == 0 { break; }
        s = scope.*.parent;
    }

    return null;
}

// =============================================================================
// Analyze Entry Point
// =============================================================================
pub fn analyze(program: *mut ast.ASTNode) -> usize {
    error_count = 0;
    scope_count = 0;
    struct_count = 0;
    current_scope = 0;

    push_scope();  // Global scope

    // First pass: collect all type and function declarations
    let mut child: *mut ast.ASTNode = program.*.children;
    while child != null {
        collect_declarations(child);
        child = child.*.next;
    }

    // Second pass: analyze bodies
    child = program.*.children;
    while child != null {
        analyze_node(child);
        child = child.*.next;
    }

    pop_scope();

    return error_count;
}

fn collect_declarations(node: *mut ast.ASTNode) -> void {
    switch node.*.type {
        case ast.NODE_FUNCTION: {
            define_symbol(&node.*.name[0], node.*.ret_type, false, true);
        }
        case ast.NODE_STRUCT_DEF: {
            register_struct(node);
        }
        case ast.NODE_CONST: {
            define_symbol(&node.*.name[0], node.*.type_info, true, false);
        }
    }
}

fn register_struct(node: *mut ast.ASTNode) -> void {
    if struct_count >= MAX_STRUCTS { return; }

    let def: *mut StructDef = &mut structs[struct_count];
    string.copy_n(&mut def.*.name[0], &node.*.name[0], 63);
    def.*.field_count = 0;
    def.*.total_size = 0;

    let mut field: *mut ast.ASTNode = node.*.children;
    while field != null && def.*.field_count < 32 {
        let idx: usize = def.*.field_count;
        string.copy_n(&mut def.*.fields[idx].name[0], &field.*.name[0], 63);
        def.*.fields[idx].type = field.*.type_info;
        def.*.total_size = def.*.total_size + ast.type_size(&field.*.type_info);
        def.*.field_count = def.*.field_count + 1;
        field = field.*.next;
    }

    struct_count = struct_count + 1;
}

// =============================================================================
// Node Analysis
// =============================================================================
fn analyze_node(node: *mut ast.ASTNode) -> void {
    if node == null { return; }

    switch node.*.type {
        case ast.NODE_FUNCTION: {
            push_scope();
            // Register parameters
            let mut param: *mut ast.ASTNode = node.*.params;
            while param != null {
                define_symbol(&param.*.name[0], param.*.type_info, false, false);
                param = param.*.next;
            }
            analyze_node(node.*.body);
            pop_scope();
        }

        case ast.NODE_BLOCK: {
            push_scope();
            let mut child: *mut ast.ASTNode = node.*.children;
            while child != null {
                analyze_node(child);
                child = child.*.next;
            }
            pop_scope();
        }

        case ast.NODE_LET: {
            if node.*.right != null {
                analyze_node(node.*.right);
            }
            if !define_symbol(&node.*.name[0], node.*.type_info, !node.*.is_mut, false) {
                error(node.*.line, "duplicate variable declaration");
            }
        }

        case ast.NODE_ASSIGN: {
            analyze_node(node.*.left);
            analyze_node(node.*.right);
            // Check mutability
            if node.*.left != null && node.*.left.*.type == ast.NODE_IDENT {
                let sym: *SymbolEntry = resolve_symbol(&node.*.left.*.name[0]);
                if sym != null && sym.*.is_const {
                    error(node.*.line, "cannot assign to constant");
                }
            }
        }

        case ast.NODE_IF: {
            analyze_node(node.*.condition);
            analyze_node(node.*.body);
            if node.*.else_body != null {
                analyze_node(node.*.else_body);
            }
        }

        case ast.NODE_WHILE: {
            analyze_node(node.*.condition);
            analyze_node(node.*.body);
        }

        case ast.NODE_FOR: {
            push_scope();
            let mut iter_type: ast.TypeInfo;
            mem.zero(cast(*mut u8, &mut iter_type), sizeof(ast.TypeInfo));
            iter_type.kind = ast.TYPE_USIZE;
            define_symbol(&node.*.name[0], iter_type, false, false);
            analyze_node(node.*.left);
            analyze_node(node.*.right);
            analyze_node(node.*.body);
            pop_scope();
        }

        case ast.NODE_RETURN: {
            if node.*.left != null {
                analyze_node(node.*.left);
            }
        }

        case ast.NODE_BINARY_OP: {
            analyze_node(node.*.left);
            analyze_node(node.*.right);
        }

        case ast.NODE_CALL: {
            analyze_node(node.*.left);
            let mut arg: *mut ast.ASTNode = node.*.children;
            while arg != null {
                analyze_node(arg);
                arg = arg.*.next;
            }
        }

        case ast.NODE_IDENT: {
            let sym: *SymbolEntry = resolve_symbol(&node.*.name[0]);
            if sym == null {
                error(node.*.line, "undefined symbol");
            }
        }

        case ast.NODE_SWITCH: {
            analyze_node(node.*.condition);
            let mut case_node: *mut ast.ASTNode = node.*.children;
            while case_node != null {
                if case_node.*.left != null {
                    analyze_node(case_node.*.left);
                }
                analyze_node(case_node.*.body);
                case_node = case_node.*.next;
            }
        }

        default: {
            // Recurse on children
            let mut child: *mut ast.ASTNode = node.*.children;
            while child != null {
                analyze_node(child);
                child = child.*.next;
            }
        }
    }
}

// =============================================================================
// Type Queries
// =============================================================================
pub fn lookup_struct(name: *u8) -> *StructDef {
    for i in 0..struct_count {
        if string.equal(&structs[i].name[0], name) {
            return &structs[i];
        }
    }
    return null;
}

pub fn get_error_count() -> usize {
    return error_count;
}
