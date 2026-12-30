//! The one internal representation of a document, and the processor that builds it from events.

const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("serializer/processor.zig");
const Error = events.Error;
const Scalar = events.Scalar;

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

    pub fn of(scalar: Scalar) Value {
        return switch (scalar) {
            .null => .null,
            .boolean => |b| .{ .boolean = b },
            .int => |i| .{ .int = i },
            .float => |f| .{ .float = f },
            .string => |s| .{ .string = s },
        };
    }

    /// The value of `key` in a map, or null.
    pub fn get(self: Value, name: []const u8) ?Value {
        const entries = switch (self) {
            .map => |m| m,
            else => return null,
        };
        for (entries) |entry| {
            if (std.mem.eql(u8, entry.key, name)) return entry.value;
        }
        return null;
    }
};

/// What a key repeated in the same map does.
pub const Repeated = enum {
    /// The later value replaces the earlier one (JSON).
    replace,
    /// The values gather in a list, in order (XML: repeated sibling elements).
    collect,
};

/// A map or a list whose end has not come yet.
const Open = union(enum) {
    map: Map,
    list: std.ArrayList(Value),

    /// The entries so far; `key` is the one waiting for its value.
    const Map = struct {
        entries: std.ArrayList(Entry) = .empty,
        key: ?[]const u8 = null,
        /// Keys that came more than once under `Repeated.collect`: the entry they replace at the end.
        gathered: std.ArrayList(Gathered) = .empty,
    };

    /// The values of a repeated key, and the place of its entry in `entries`.
    const Gathered = struct { index: usize, items: std.ArrayList(Value) };
};

/// Builds the tree from events; `a` should be an arena, the tree is freed with it.
pub const TreeProcessor = struct {
    a: Allocator,
    repeated: Repeated,
    open: std.ArrayList(Open) = .empty,
    result: ?Value = null,
    done: bool = false,

    pub fn init(a: Allocator, repeated: Repeated) TreeProcessor {
        return .{ .a = a, .repeated = repeated };
    }

    /// The document; null when it was empty.
    pub fn tree(self: *TreeProcessor) Error!?Value {
        if (self.open.items.len > 0) return error.OutOfOrder;
        return self.result;
    }

    pub fn processor(self: *TreeProcessor) events.Processor {
        return .from(self);
    }

    pub fn startMap(self: *TreeProcessor) Error!void {
        try self.open.append(self.a, .{ .map = .{} });
    }

    pub fn key(self: *TreeProcessor, name: []const u8) Error!void {
        const top = try self.map();
        if (top.key != null) return error.OutOfOrder;
        top.key = name;
    }

    pub fn endMap(self: *TreeProcessor) Error!void {
        const top = try self.map();
        if (top.key != null) return error.OutOfOrder;
        for (top.gathered.items) |*g| top.entries.items[g.index].value = .{ .list = try g.items.toOwnedSlice(self.a) };
        const entries = try top.entries.toOwnedSlice(self.a);
        _ = self.open.pop();
        try self.value(.{ .map = entries });
    }

    pub fn startList(self: *TreeProcessor) Error!void {
        try self.open.append(self.a, .{ .list = .empty });
    }

    pub fn endList(self: *TreeProcessor) Error!void {
        if (self.open.items.len == 0) return error.OutOfOrder;
        const top = &self.open.items[self.open.items.len - 1];
        const items = switch (top.*) {
            .list => |*l| try l.toOwnedSlice(self.a),
            .map => return error.OutOfOrder,
        };
        _ = self.open.pop();
        try self.value(.{ .list = items });
    }

    pub fn scalar(self: *TreeProcessor, s: Scalar) Error!void {
        try self.value(.of(s));
    }

    fn map(self: *TreeProcessor) Error!*Open.Map {
        if (self.open.items.len == 0) return error.OutOfOrder;
        return switch (self.open.items[self.open.items.len - 1]) {
            .map => |*m| m,
            .list => error.OutOfOrder,
        };
    }

    fn value(self: *TreeProcessor, v: Value) Error!void {
        if (self.open.items.len == 0) {
            if (self.done) return error.OutOfOrder;
            self.result = v;
            self.done = true;
            return;
        }
        switch (self.open.items[self.open.items.len - 1]) {
            .list => |*l| try l.append(self.a, v),
            .map => |*m| try self.put(m, v),
        }
    }

    fn put(self: *TreeProcessor, m: *Open.Map, v: Value) Error!void {
        const name = m.key orelse return error.OutOfOrder;
        m.key = null;
        for (m.entries.items, 0..) |*entry, index| {
            if (!std.mem.eql(u8, entry.key, name)) continue;
            if (self.repeated == .replace) entry.value = v else try self.gather(m, index, v);
            return;
        }
        try m.entries.append(self.a, .{ .key = name, .value = v });
    }

    /// The second value of a key turns it into a list; the next ones join it.
    fn gather(self: *TreeProcessor, m: *Open.Map, index: usize, v: Value) Error!void {
        for (m.gathered.items) |*g| {
            if (g.index != index) continue;
            try g.items.append(self.a, v);
            return;
        }
        var items: std.ArrayList(Value) = .empty;
        try items.append(self.a, m.entries.items[index].value);
        try items.append(self.a, v);
        try m.gathered.append(self.a, .{ .index = index, .items = items });
    }
};
