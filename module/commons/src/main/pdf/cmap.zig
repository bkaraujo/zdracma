//! The map of codes to text of a font (`/ToUnicode`): `bfchar` and `bfrange`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget.zig").Budget;
const objects = @import("pdf/object.zig");
const Parser = objects.Parser;
const Value = objects.Value;

/// The text of each code, in UTF-8; a code may stand for more than one character.
pub const Map = std.array_hash_map.Auto(u32, []const u8);

/// The longest text of a code, in bytes of UTF-16, as the standard says.
const text_max = 512;

/// Fills `map` as the operators of the stream come, each after its operands.
const Reader = struct {
    budget: *Budget,
    a: Allocator,
    map: Map = .empty,
    /// The operands since the last operator.
    pending: std.ArrayList(Value) = .empty,

    fn operator(self: *Reader, name: []const u8) objects.Error!void {
        const items = self.pending.items;
        if (std.mem.eql(u8, name, "endbfchar")) {
            var i: usize = 0;
            while (i + 1 < items.len) : (i += 2) try self.put(codeOf(items[i].asString()), items[i + 1].asString(), 0);
        }
        if (std.mem.eql(u8, name, "endbfrange")) {
            var i: usize = 0;
            while (i + 2 < items.len) : (i += 3) try self.range(items[i..][0..3]);
        }
        self.pending.clearRetainingCapacity();
    }

    /// `from to text` or `from to [text…]`.
    fn range(self: *Reader, items: *const [3]Value) objects.Error!void {
        const from = codeOf(items[0].asString());
        const to = codeOf(items[1].asString());
        if (to < from or to - from > 0xFFFF) return;
        try self.budget.spend(to - from + 1);
        const listed = items[2].asArray();
        for (0..to - from + 1) |i| {
            const code = from + @as(u32, @intCast(i));
            if (items[2] == .string) {
                try self.put(code, items[2].string, @intCast(i));
            } else if (i < listed.len) try self.put(code, listed[i].asString(), 0);
        }
    }

    /// The text is UTF-16 big endian; `add` goes to its last unit.
    fn put(self: *Reader, code: u32, units: []const u8, add: u16) objects.Error!void {
        if (units.len > text_max) return error.Unreadable;
        var list: std.ArrayList(u16) = .empty;
        var i: usize = 0;
        while (i + 1 < units.len) : (i += 2) try list.append(self.a, std.mem.readInt(u16, units[i..][0..2], .big));
        if (list.items.len == 0) return;
        list.items[list.items.len - 1] +%= add;
        const text = std.unicode.utf16LeToUtf8Alloc(self.a, list.items) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return,
        };
        try self.map.put(self.a, code, text);
    }
};

fn codeOf(bytes: []const u8) u32 {
    var result: u32 = 0;
    for (bytes[0..@min(bytes.len, 4)]) |byte| result = result * 256 + byte;
    return result;
}

pub fn parse(budget: *Budget, data: []const u8) objects.Error!Map {
    const a = budget.allocator();
    var reader: Reader = .{ .budget = budget, .a = a };
    try budget.spend(data.len);
    var parser: Parser = .{ .a = a, .bytes = data };
    while (!parser.done()) {
        const value = try parser.value();
        switch (value) {
            .word => |name| try reader.operator(name),
            else => try reader.pending.append(a, value),
        }
    }
    return reader.map;
}
