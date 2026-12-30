//! The filters of the streams: Flate, with the predictors of PNG, and ASCII hexadecimal.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget.zig").Budget;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Error = objects.Error;
const Value = objects.Value;

/// Greater than this is not a document of a bank.
const size_max = 1 << 26;
/// More filters than this, one over the other, are not of a document either.
const filters_max = 8;

/// The content of `data`, the bytes of a stream already decrypted.
pub fn decode(budget: *Budget, dict: Dict, data: []const u8) Error![]const u8 {
    const filters = listed(dict.get("Filter"));
    const params = listed(dict.get("DecodeParms"));
    if (filters.items().len > filters_max) return error.Unreadable;
    var result = data;
    for (filters.items(), 0..) |filter, i| {
        const parm = if (i < params.items().len) params.items()[i].asDict() else Dict{};
        try budget.spend(result.len + parm.entries.len);
        result = try one(budget, filter.asName(), parm, result);
    }
    return result;
}

/// One or a list of them.
const Listed = struct {
    single: [1]Value = undefined,
    many: ?[]const Value = null,

    fn items(self: *const Listed) []const Value {
        return self.many orelse &self.single;
    }
};

fn listed(value: Value) Listed {
    return switch (value) {
        .null => .{ .many = &.{} },
        .array => |array| .{ .many = array },
        else => .{ .single = .{value} },
    };
}

fn one(budget: *Budget, name: []const u8, params: Dict, data: []const u8) Error![]const u8 {
    const a = budget.allocator();
    if (std.mem.eql(u8, name, "ASCIIHexDecode")) {
        const end = std.mem.findScalar(u8, data, '>') orelse data.len;
        return objects.decodeHex(a, data[0..end]);
    }
    if (!std.mem.eql(u8, name, "FlateDecode")) return error.Unreadable;
    const inflated = try inflate(budget, data);
    return if (params.get("Predictor").asNumber() < 10) inflated else unpredict(a, params, inflated);
}

fn inflate(budget: *Budget, data: []const u8) Error![]const u8 {
    var input: std.Io.Reader = .fixed(data);
    const window = try budget.inflating();
    var stream: std.compress.flate.Decompress = .init(&input, .zlib, window);
    return stream.reader.allocRemaining(budget.allocator(), .limited(size_max)) catch |err| switch (err) {
        error.OutOfMemory => error.OutOfMemory,
        else => error.Unreadable,
    };
}

/// Bytes of a pixel, at least one, and of a row without the byte of its filter.
const Shape = struct { pixel: usize, row: usize };

fn shapeOf(params: Dict) Error!Shape {
    const colors = @max(params.get("Colors").asIndex(), 1);
    const bits = if (params.get("BitsPerComponent") == .null) 8 else params.get("BitsPerComponent").asIndex();
    const columns = @max(params.get("Columns").asIndex(), 1);
    if (colors > 32 or bits > 16 or columns > 1 << 16) return error.Unreadable;
    return .{ .pixel = @max(colors * bits / 8, 1), .row = (colors * bits * columns + 7) / 8 };
}

/// Each row starts with the filter of PNG it was written with.
fn unpredict(a: Allocator, params: Dict, data: []const u8) Error![]const u8 {
    const shape = try shapeOf(params);
    var result: std.ArrayList(u8) = .empty;
    var at: usize = 0;
    while (at + shape.row + 1 <= data.len) : (at += shape.row + 1) {
        const start = result.items.len;
        try result.appendSlice(a, data[at + 1 ..][0..shape.row]);
        try unfilter(result.items, start, shape, data[at]);
    }
    return result.items;
}

/// Undoes the filter of the row that starts at `start`; those before it are already done.
fn unfilter(done: []u8, start: usize, shape: Shape, filter: u8) Error!void {
    for (start..done.len) |i| done[i] +%= try neighboursOf(done, start, shape, i).predicted(filter);
}

fn neighboursOf(done: []const u8, start: usize, shape: Shape, i: usize) Neighbours {
    const inside = i - start >= shape.pixel;
    const under = start >= shape.row;
    return .{
        .left = if (inside) done[i - shape.pixel] else 0,
        .up = if (under) done[i - shape.row] else 0,
        .corner = if (under and inside) done[i - shape.row - shape.pixel] else 0,
    };
}

/// The bytes already decoded that a filter predicts one from: a pixel to the left, a row up, and both. Outside of the
/// image they are zero.
const Neighbours = struct {
    left: u8,
    up: u8,
    corner: u8,

    fn predicted(self: Neighbours, filter: u8) Error!u8 {
        return switch (filter) {
            0 => 0,
            1 => self.left,
            2 => self.up,
            3 => @intCast((@as(u16, self.left) + self.up) / 2),
            4 => self.paeth(),
            else => error.Unreadable,
        };
    }

    fn paeth(self: Neighbours) u8 {
        const estimate = @as(i16, self.left) + self.up - self.corner;
        const left = @abs(estimate - self.left);
        const up = @abs(estimate - self.up);
        const corner = @abs(estimate - self.corner);
        if (left <= up and left <= corner) return self.left;
        return if (up <= corner) self.up else self.corner;
    }
};
