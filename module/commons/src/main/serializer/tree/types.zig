//! The types of `serializer/tree`: the one internal representation of a document, and the processor that builds it from
//! events. The functions are in the other files of the directory; a type names the ones that are its methods.
const std = @import("std");

const builders = @import("serializer/tree/builder.zig");
const values = @import("serializer/tree/value.zig");

/// One key of a map and its value.
pub const Entry = struct { key: []const u8, value: Value };

/// Maps keep the order of the source; text lives as long as the allocator (an arena) that built the tree.
pub const Value = union(enum) {
    null,
    boolean: bool,
    int: i64,
    float: f64,
    string: []const u8,
    list: []const Value,
    map: []const Entry,

    pub const of = values.of;
    pub const get = values.get;
};

/// What a key repeated in the same map does.
pub const Repeated = enum {
    /// The later value replaces the earlier one (JSON).
    replace,
    /// The values gather in a list, in order (XML: repeated sibling elements).
    collect,
};

/// A map or a list whose end has not come yet.
pub const Open = union(enum) {
    map: Map,
    list: std.ArrayList(Value),

    /// The entries so far; `key` is the one waiting for its value.
    pub const Map = struct {
        entries: std.ArrayList(Entry) = .empty,
        key: ?[]const u8 = null,
        /// Keys that came more than once under `Repeated.collect`: the entry they replace at the end.
        gathered: std.ArrayList(Gathered) = .empty,
    };

    /// The values of a repeated key, and the place of its entry in `entries`.
    pub const Gathered = struct { index: usize, items: std.ArrayList(Value) };
};

/// Builds the tree from events; `a` should be an arena, the tree is freed with it.
pub const TreeProcessor = struct {
    a: std.mem.Allocator,
    repeated: Repeated,
    open: std.ArrayList(Open) = .empty,
    result: ?Value = null,
    done: bool = false,

    pub const init = builders.init;
    pub const tree = builders.tree;
    pub const processor = builders.processor;
    pub const startMap = builders.startMap;
    pub const key = builders.key;
    pub const endMap = builders.endMap;
    pub const startList = builders.startList;
    pub const endList = builders.endList;
    pub const scalar = builders.scalar;
};
