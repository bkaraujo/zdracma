//! The functions of `TreeProcessor`, which builds a tree from events.
const std = @import("std");

const events = @import("serializer/event/types.zig");
const types = @import("serializer/tree/types.zig");

pub fn init(a: std.mem.Allocator, repeated: types.Repeated) types.TreeProcessor {
    return .{ .a = a, .repeated = repeated };
}

/// The document; null when it was empty.
pub fn tree(self: *types.TreeProcessor) events.Error!?types.Value {
    if (self.open.items.len > 0) return error.OutOfOrder;
    return self.result;
}

pub fn processor(self: *types.TreeProcessor) events.Processor {
    return .from(self);
}

pub fn startMap(self: *types.TreeProcessor) events.Error!void {
    try self.open.append(self.a, .{ .map = .{} });
}

pub fn key(self: *types.TreeProcessor, name: []const u8) events.Error!void {
    const top = try map(self);
    if (top.key != null) return error.OutOfOrder;
    top.key = name;
}

pub fn endMap(self: *types.TreeProcessor) events.Error!void {
    const top = try map(self);
    if (top.key != null) return error.OutOfOrder;
    for (top.gathered.items) |*g| top.entries.items[g.index].value = .{ .list = try g.items.toOwnedSlice(self.a) };
    const entries = try top.entries.toOwnedSlice(self.a);
    _ = self.open.pop();
    try value(self, .{ .map = entries });
}

pub fn startList(self: *types.TreeProcessor) events.Error!void {
    try self.open.append(self.a, .{ .list = .empty });
}

pub fn endList(self: *types.TreeProcessor) events.Error!void {
    if (self.open.items.len == 0) return error.OutOfOrder;
    const top = &self.open.items[self.open.items.len - 1];
    const items = switch (top.*) {
        .list => |*l| try l.toOwnedSlice(self.a),
        .map => return error.OutOfOrder,
    };
    _ = self.open.pop();
    try value(self, .{ .list = items });
}

pub fn scalar(self: *types.TreeProcessor, s: events.Scalar) events.Error!void {
    try value(self, .of(s));
}

/// The map open last, which must be the innermost.
fn map(self: *types.TreeProcessor) events.Error!*types.Open.Map {
    if (self.open.items.len == 0) return error.OutOfOrder;
    return switch (self.open.items[self.open.items.len - 1]) {
        .map => |*m| m,
        .list => error.OutOfOrder,
    };
}

fn value(self: *types.TreeProcessor, v: types.Value) events.Error!void {
    if (self.open.items.len == 0) {
        if (self.done) return error.OutOfOrder;
        self.result = v;
        self.done = true;
        return;
    }
    switch (self.open.items[self.open.items.len - 1]) {
        .list => |*l| try l.append(self.a, v),
        .map => |*m| try put(self, m, v),
    }
}

fn put(self: *types.TreeProcessor, m: *types.Open.Map, v: types.Value) events.Error!void {
    const name = m.key orelse return error.OutOfOrder;
    m.key = null;
    for (m.entries.items, 0..) |*entry, index| {
        if (!std.mem.eql(u8, entry.key, name)) continue;
        if (self.repeated == .replace) entry.value = v else try gather(self, m, index, v);
        return;
    }
    try m.entries.append(self.a, .{ .key = name, .value = v });
}

/// The second value of a key turns it into a list; the next ones join it.
fn gather(self: *types.TreeProcessor, m: *types.Open.Map, index: usize, v: types.Value) events.Error!void {
    for (m.gathered.items) |*g| {
        if (g.index != index) continue;
        try g.items.append(self.a, v);
        return;
    }
    var items: std.ArrayList(types.Value) = .empty;
    try items.append(self.a, m.entries.items[index].value);
    try items.append(self.a, v);
    try m.gathered.append(self.a, .{ .index = index, .items = items });
}
