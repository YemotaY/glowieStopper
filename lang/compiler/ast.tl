// =============================================================================
// tLang Compiler (tlc) — AST Node Definitions
// =============================================================================
// All syntax tree node types used by the parser and consumed by codegen.
// =============================================================================

module lang.compiler.ast;

import lib.core.mem;

// =============================================================================
// Node Types
// =============================================================================
pub const NODE_PROGRAM:        u8 = 1;
pub const NODE_FUNCTION:       u8 = 2;
pub const NODE_PARAM:          u8 = 3;
pub const NODE_BLOCK:          u8 = 4;
pub const NODE_RETURN:         u8 = 5;
pub const NODE_LET:            u8 = 6;
pub const NODE_ASSIGN:         u8 = 7;
pub const NODE_IF:             u8 = 8;
pub const NODE_WHILE:          u8 = 9;
pub const NODE_FOR:            u8 = 10;
pub const NODE_BREAK:          u8 = 11;
pub const NODE_CONTINUE:       u8 = 12;
pub const NODE_CALL:           u8 = 13;
pub const NODE_BINARY_OP:      u8 = 14;
pub const NODE_UNARY_OP:       u8 = 15;
pub const NODE_INT_LIT:        u8 = 16;
pub const NODE_STR_LIT:        u8 = 17;
pub const NODE_BOOL_LIT:       u8 = 18;
pub const NODE_IDENT:          u8 = 19;
pub const NODE_FIELD_ACCESS:   u8 = 20;
pub const NODE_INDEX:          u8 = 21;
pub const NODE_DEREF:          u8 = 22;
pub const NODE_ADDR_OF:        u8 = 23;
pub const NODE_CAST:           u8 = 24;
pub const NODE_STRUCT_DEF:     u8 = 25;
pub const NODE_ENUM_DEF:       u8 = 26;
pub const NODE_IMPL:           u8 = 27;
pub const NODE_IMPORT:         u8 = 28;
pub const NODE_MODULE:         u8 = 29;
pub const NODE_SWITCH:         u8 = 30;
pub const NODE_CASE:           u8 = 31;
pub const NODE_CONST:          u8 = 32;
pub const NODE_ASM:            u8 = 33;
pub const NODE_DEFER:          u8 = 34;
pub const NODE_ARRAY_LIT:      u8 = 35;
pub const NODE_STRUCT_LIT:     u8 = 36;
pub const NODE_SIZEOF:         u8 = 37;

// =============================================================================
// Type Descriptors
// =============================================================================
pub const TYPE_VOID:    u8 = 0;
pub const TYPE_BOOL:    u8 = 1;
pub const TYPE_U8:      u8 = 2;
pub const TYPE_U16:     u8 = 3;
pub const TYPE_U32:     u8 = 4;
pub const TYPE_U64:     u8 = 5;
pub const TYPE_I8:      u8 = 6;
pub const TYPE_I16:     u8 = 7;
pub const TYPE_I32:     u8 = 8;
pub const TYPE_I64:     u8 = 9;
pub const TYPE_USIZE:   u8 = 10;
pub const TYPE_ISIZE:   u8 = 11;
pub const TYPE_PTR:     u8 = 12;   // Pointer to inner type
pub const TYPE_ARRAY:   u8 = 13;   // Fixed-size array
pub const TYPE_STRUCT:  u8 = 14;
pub const TYPE_ENUM:    u8 = 15;
pub const TYPE_FUNC:    u8 = 16;

pub struct TypeInfo {
    kind:         u8,
    name:         [u8; 64],
    inner:        *mut TypeInfo,   // For ptr/array
    array_size:   u64,             // For fixed arrays
    is_mut:       bool,
    is_volatile:  bool,
}

// =============================================================================
// Operator Types
// =============================================================================
pub const OP_ADD:     u8 = 1;
pub const OP_SUB:     u8 = 2;
pub const OP_MUL:     u8 = 3;
pub const OP_DIV:     u8 = 4;
pub const OP_MOD:     u8 = 5;
pub const OP_AND:     u8 = 6;
pub const OP_OR:      u8 = 7;
pub const OP_XOR:     u8 = 8;
pub const OP_SHL:     u8 = 9;
pub const OP_SHR:     u8 = 10;
pub const OP_LAND:    u8 = 11;  // &&
pub const OP_LOR:     u8 = 12;  // ||
pub const OP_EQ:      u8 = 13;
pub const OP_NE:      u8 = 14;
pub const OP_LT:      u8 = 15;
pub const OP_LE:      u8 = 16;
pub const OP_GT:      u8 = 17;
pub const OP_GE:      u8 = 18;
pub const OP_NOT:     u8 = 19;  // Unary !
pub const OP_NEG:     u8 = 20;  // Unary -
pub const OP_BITNOT:  u8 = 21;  // Unary ~

// =============================================================================
// AST Node (tagged union via type field + child pointers)
// =============================================================================
pub struct ASTNode {
    type:     u8,
    line:     u32,
    col:      u32,

    // Name (for functions, variables, structs, fields)
    name:     [u8; 64],

    // Type annotation
    type_info: TypeInfo,

    // Operator (for binary/unary ops)
    op:       u8,

    // Literal values
    int_val:  u64,
    str_val:  [u8; 256],
    bool_val: bool,

    // Flags
    is_pub:   bool,
    is_mut:   bool,

    // Children (linked list)
    children: *mut ASTNode,  // First child
    next:     *mut ASTNode,  // Next sibling

    // Binary op specific
    left:     *mut ASTNode,
    right:    *mut ASTNode,

    // If/while condition + body
    condition: *mut ASTNode,
    body:      *mut ASTNode,
    else_body: *mut ASTNode,

    // Function params
    params:    *mut ASTNode,
    ret_type:  TypeInfo,
}

// =============================================================================
// Node Pool (arena allocator for AST nodes)
// =============================================================================
const MAX_NODES: usize = 65536;
let mut node_pool: [ASTNode; 65536];
let mut node_count: usize = 0;

pub fn alloc_node(type: u8, line: u32) -> *mut ASTNode {
    if node_count >= MAX_NODES {
        return null;
    }

    let node: *mut ASTNode = &mut node_pool[node_count];
    mem.zero(cast(*mut u8, node), sizeof(ASTNode));
    node.*.type = type;
    node.*.line = line;
    node_count = node_count + 1;

    return node;
}

pub fn reset_pool() -> void {
    node_count = 0;
}

// =============================================================================
// Helper: add child to parent
// =============================================================================
pub fn add_child(parent: *mut ASTNode, child: *mut ASTNode) -> void {
    if parent.*.children == null {
        parent.*.children = child;
    } else {
        let mut last: *mut ASTNode = parent.*.children;
        while last.*.next != null {
            last = last.*.next;
        }
        last.*.next = child;
    }
}

pub fn type_size(t: *TypeInfo) -> usize {
    switch t.*.kind {
        case TYPE_VOID:   { return 0; }
        case TYPE_BOOL:   { return 1; }
        case TYPE_U8:     { return 1; }
        case TYPE_I8:     { return 1; }
        case TYPE_U16:    { return 2; }
        case TYPE_I16:    { return 2; }
        case TYPE_U32:    { return 4; }
        case TYPE_I32:    { return 4; }
        case TYPE_U64:    { return 8; }
        case TYPE_I64:    { return 8; }
        case TYPE_USIZE:  { return 8; }
        case TYPE_ISIZE:  { return 8; }
        case TYPE_PTR:    { return 8; }
        case TYPE_ARRAY:  { return cast(usize, t.*.array_size) * type_size(t.*.inner); }
        default:          { return 8; }
    }
}
