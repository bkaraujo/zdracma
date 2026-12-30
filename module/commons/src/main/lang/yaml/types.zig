//! The types of `lang/yaml`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `printer.text()` reaches `printer.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const emitters = @import("lang/yaml/emitter.zig");
const printers = @import("lang/yaml/printer.zig");
const printing = @import("serializer/printing.zig");
const events = @import("serializer/processor.zig");

/// A line of the source, of which it is a slice; `indent` is how many spaces it begins with.
pub const Line = struct {
    /// The line as written, without its line break.
    raw: []const u8,
    indent: usize,
    /// What the line says: no indentation, no comment, no trailing space; empty for a blank or comment line.
    text: []const u8,
};

/// YAML text as events. On `error.Syntax`, `position` is the line (counting from 1).
pub const Emitter = struct {
    source: []const u8,
    a: Allocator,
    position: usize = 1,
    rows: []Line = &.{},
    at: usize = 0,
    depth: events.Depth = .{},

    pub const emit = emitters.emit;
};

/// Reads the value written in `text`, from `at` on, and sends it as events.
pub const Flow = struct {
    a: Allocator,
    text: []const u8,
    at: usize = 0,
    depth: events.Depth = .{},
};

/// How an open container begins on its first child: at the document start, after `key:`, or after a `- `.
pub const Lead = enum { root, after_key, dash };

/// An open map or list, with `count` children so far. `woken`: what opens it was already written, which waits for the
/// first child because an empty one is `{}` or `[]`.
pub const Frame = struct {
    is_list: bool,
    /// The column of its children.
    column: usize,
    lead: Lead,
    /// For `.dash`: the column of the list that holds the container.
    dash_column: usize = 0,
    woken: bool = false,
    count: usize = 0,
    /// A map whose key was written and whose value has not.
    awaiting: bool = false,
};

/// Writes the events it receives, by `processor`, as YAML; `text` gives the result. `started`: the document has its
/// value, and takes no other at the root.
pub const Printer = struct {
    out: printing.Output,
    frames: std.ArrayList(Frame) = .empty,
    /// The cursor already sits where the next child goes (right after `- `, or on the line after `key:`).
    fresh: bool = true,
    started: bool = false,

    pub const init = printers.init;
    pub const text = printers.text;
    pub const processor = printers.processor;
    pub const startMap = printers.startMap;
    pub const startList = printers.startList;
    pub const key = printers.key;
    pub const endMap = printers.endMap;
    pub const endList = printers.endList;
    pub const scalar = printers.scalar;
};
