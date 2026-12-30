//! YAML, the subset configuration uses: block mappings and sequences (a sequence may sit at its key's indentation), flow
//! `[a, b]` / `{a: 1}` and quoted scalars on one line, `|` / `>` blocks with `-` / `+` chomping, comments and a leading
//! `---`. Scalars follow the core schema (`null`/`~`, booleans, decimal/`0x`/`0o` integers, floats, `.inf`, `.nan`); keys
//! are always text. Refused (`error.Syntax`, with the line in `position`): anchors, aliases, tags, directives, `?` keys,
//! multi-line plain or quoted scalars, a second document, tabs in the indentation, duplicate keys, more than
//! `serializer.max_depth` blocks (or flow collections in one line) one inside the other.
//!
//! This file is the public API; the files of `lang/yaml/` are private.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/yaml/types.zig");
pub const Emitter = types.Emitter;
pub const Printer = types.Printer;
const serializer = @import("serializer.zig");

/// The tree of a YAML text, built in `a` (an arena); null for an empty text.
pub fn parse(a: Allocator, text: []const u8) serializer.Error!?serializer.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return serializer.build(a, &emitter, .replace);
}

/// Any value as YAML text, owned by the caller (`a` should be an arena).
pub fn write(a: Allocator, value: anytype) serializer.Error![]u8 {
    var printer = Printer.init(a);
    try serializer.emitValue(printer.processor(), value);
    return printer.text();
}
