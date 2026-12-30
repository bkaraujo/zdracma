//! The types of `pdf/document`: a document open, where each object is. The functions are in `file.zig`; a type names the
//! ones that are its methods.
const std = @import("std");

const Budget = @import("pdf/budget/types.zig").Budget;
const files = @import("pdf/document/file.zig");
const Cipher = @import("pdf/encryption/types.zig").Cipher;
const Font = @import("pdf/font/types.zig").Font;
const Value = @import("pdf/object/types.zig").Value;
const Table = @import("pdf/xref/types.zig").Table;

/// An object stream, decoded once for all of its objects: where each one starts, from `data`.
pub const Holder = struct { data: []const u8, starts: []const usize };

/// An open document. `bytes` is the whole file, which has to live as long as it; `cipher` is null when the document is
/// not encrypted; `cache` has the objects already read, by number.
pub const File = struct {
    /// That of `budget`.
    a: std.mem.Allocator,
    budget: *Budget,
    bytes: []const u8,
    table: Table,
    cipher: ?Cipher = null,
    cache: std.array_hash_map.Auto(u32, Value) = .empty,
    holders: std.array_hash_map.Auto(u32, Holder) = .empty,
    /// Those already loaded, by the number of the object.
    fonts: std.array_hash_map.Auto(u32, *const Font) = .empty,
    /// References under way: a cycle is not a document.
    depth: u8 = 0,

    pub const open = files.open;
    pub const resolve = files.resolve;
    pub const get = files.get;
    pub const content = files.content;
};
