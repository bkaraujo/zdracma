//! The types of `pdf/xref`: where the objects of a document are. The functions are in the other files of the directory; a
//! type names the ones that are its methods.
const std = @import("std");

const Budget = @import("pdf/budget/types.zig").Budget;
const Dict = @import("pdf/object/types.zig").Dict;
const streams = @import("pdf/xref/stream.zig");
const tables = @import("pdf/xref/xref.zig");

/// An object inside an object stream: the number of the stream, and its place among the objects there.
pub const Packed = struct { stream: u32, index: u32 };

/// Where an object is: at a byte of the file, or inside an object stream.
pub const Entry = union(enum) { offset: usize, packed_in: Packed };

/// Where each object in use is, by its number. The sections are read from the newest: an entry already there stays.
pub const Table = struct {
    entries: std.array_hash_map.Auto(u32, Entry) = .empty,
    /// That of the newest section.
    trailer: Dict = .{},

    pub const add = tables.add;
};

/// Reads the sections into `table`.
pub const Reader = struct {
    budget: *Budget,
    a: std.mem.Allocator,
    bytes: []const u8,
    table: Table = .{},
    /// Where the sections read start: one that comes again is a loop.
    seen: std.array_hash_map.Auto(usize, void) = .empty,

    pub const section = tables.section;
};

/// How many bytes each of the three fields of a row of a cross reference stream has: the kind of the entry and two
/// numbers, whose meaning depends on it.
pub const Widths = struct {
    fields: [3]usize,

    pub const row = streams.row;
    pub const value = streams.value;
};
