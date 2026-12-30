//! The types of `lang/json`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `printer.text()` reaches `printer.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const emitters = @import("lang/json/emitter.zig");
const printers = @import("lang/json/printer.zig");
const printing = @import("serializer/printing.zig");
const events = @import("serializer/processor.zig");

/// JSON text as events, by recursive descent: one value and nothing but whitespace after it (an empty text is an empty
/// document). A key repeated in an object is sent again (the processor decides). On `error.Syntax`, `position` is where.
pub const Emitter = struct {
    source: []const u8,
    position: usize = 0,
    /// Holds the decoded text of strings with escapes; strings without escapes point into `source`.
    a: Allocator,
    depth: events.Depth = .{},

    pub const emit = emitters.emit;
};

/// Document events as JSON text: compact, or pretty — indented by two, one member or item per line, `"key": value`,
/// empty ones as `{}` and `[]`.
pub const Printer = struct {
    out: printing.Output,
    pretty: bool,
    /// How many members or items each open container has received so far.
    counts: std.ArrayList(usize) = .empty,
    /// A key was just written: its value follows on the same line.
    after_key: bool = false,

    pub const init = printers.init;
    pub const text = printers.text;
    pub const processor = printers.processor;
    pub const startMap = printers.startMap;
    pub const key = printers.key;
    pub const endMap = printers.endMap;
    pub const startList = printers.startList;
    pub const endList = printers.endList;
    pub const scalar = printers.scalar;
};
