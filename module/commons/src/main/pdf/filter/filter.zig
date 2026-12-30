//! The filters of the streams: Flate, with the predictors of PNG, and ASCII hexadecimal.
const std = @import("std");

const Budget = @import("pdf/budget/types.zig").Budget;
const Listed = @import("pdf/filter/types.zig").Listed;
const objects = @import("pdf/object/types.zig");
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

pub fn items(self: *const Listed) []const Value {
    return self.many orelse &self.single;
}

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
        const characters = @import("pdf/object/characters.zig");
        const end = std.mem.findScalar(u8, data, '>') orelse data.len;
        return characters.decodeHex(a, data[0..end]);
    }
    if (!std.mem.eql(u8, name, "FlateDecode")) return error.Unreadable;
    const inflated = try inflate(budget, data);

    const predictor = @import("pdf/filter/predictor.zig");
    return if (params.get("Predictor").asNumber() < 10) inflated else predictor.unpredict(a, params, inflated);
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
