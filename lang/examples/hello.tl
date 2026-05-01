// =============================================================================
// glowieStopper Example: Hello World
// =============================================================================
// The simplest tLang program. Prints "Hello, glowieStopper!" and exits.
//
// Build:  tlc hello.tl -o hello.tobj
//         tlink hello.tobj lib/*.tobj -o hello
// =============================================================================

module examples.hello;

import lib.io.print;

pub fn main() -> i32 {
    print.println("Hello, glowieStopper!");
    return 0;
}
