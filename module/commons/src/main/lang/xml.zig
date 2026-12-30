//! XML: text to document events and back. Root = document (its name discarded on reading); attributes and child
//! elements become keys (the namespace prefix disappears, `xmlns` attributes are dropped); repeated siblings become a
//! list when the tree is built with `.collect` — a single item is not a list; text next to attributes or children
//! becomes the `value` key; an empty element is null; every scalar is text. A DTD is refused (no external entities).
//!
//! This file is the public API; the files of `lang/xml/` are private.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/xml/types.zig");
pub const Emitter = types.Emitter;
pub const Printer = types.Printer;
const serializer = @import("serializer.zig");

/// The tree of an XML text, built in `a` (an arena); repeated siblings are lists. Null for an empty text.
pub fn parse(a: Allocator, text: []const u8) serializer.Error!?serializer.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return serializer.build(a, &emitter, .collect);
}

/// Any value as XML text in the element `root`, owned by the caller (`a` should be an arena).
pub fn write(a: Allocator, value: anytype, root: []const u8, pretty: bool) serializer.Error![]u8 {
    var printer = Printer.init(a, root, pretty);
    try serializer.emitValue(printer.processor(), value);
    return printer.text();
}
