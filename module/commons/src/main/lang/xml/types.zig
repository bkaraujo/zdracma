//! The types of `lang/xml`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `printer.text()` reaches `printer.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const emitters = @import("lang/xml/emitter.zig");
const printers = @import("lang/xml/printer.zig");
const printing = @import("serializer/printing.zig");
const events = @import("serializer/processor.zig");

/// `name` without its prefix, `value` with its entities decoded.
pub const Attribute = struct { name: []const u8, value: []const u8 };
/// An element inside another, by its name without the prefix.
pub const Child = struct { name: []const u8, element: Element };
/// An element as read; `text` puts together all the text directly inside it.
pub const Element = struct { attributes: []const Attribute, children: []const Child, text: []const u8 };

/// XML text as events. `position` says where on `error.Syntax`.
pub const Emitter = struct {
    source: []const u8,
    position: usize = 0,
    a: Allocator,
    depth: events.Depth = .{},

    pub const emit = emitters.emit;
};

/// An open container: a map is an element; a list repeats `name`, inside `wrapper` when it has no key of its own.
pub const Frame = struct { name: []const u8, is_list: bool, wrapper: ?[]const u8 = null, key: ?[]const u8 = null, count: usize = 0 };

/// Document events as XML text: a key is an element (never an attribute), a list under a key repeats the element, a
/// loose list becomes `<item>`; the document sits in `root`. Pretty: indented by two, a text element on one line.
pub const Printer = struct {
    out: printing.Output,
    root: []const u8,
    pretty: bool,
    frames: std.ArrayList(Frame) = .empty,
    started: bool = false,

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
