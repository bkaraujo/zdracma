//! JSON: text to document events and back. Numbers without a fraction or exponent are integers, others floats.
//!
//! This file is the public API; the files of `lang/json/` are private.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("lang/json/types.zig");
pub const Emitter = types.Emitter;
pub const Printer = types.Printer;
const serializer = @import("serializer.zig");

/// The tree of a JSON text, built in `a` (an arena); null for an empty text. `error.Syntax` for invalid JSON.
pub fn parse(a: Allocator, text: []const u8) serializer.Error!?serializer.Value {
    var emitter: Emitter = .{ .source = text, .a = a };
    return serializer.build(a, &emitter, .replace);
}

/// Any value (`serializer.emitValue`) as JSON text, owned by the caller.
pub fn write(a: Allocator, value: anytype, pretty: bool) serializer.Error![]u8 {
    var printer = Printer.init(a, pretty);
    try serializer.emitValue(printer.processor(), value);
    return printer.text();
}
