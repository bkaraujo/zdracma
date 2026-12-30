//! A section of the cross reference kept as a stream: rows of three fields, whose widths the document says.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget/types.zig").Budget;
const objects = @import("pdf/object/types.zig");
const Dict = objects.Dict;
const Error = objects.Error;
const types = @import("pdf/xref/types.zig");
const Table = types.Table;
const Widths = types.Widths;

/// Adds the entries of the section to `table`, and gives its trailer.
pub fn read(budget: *Budget, table: *Table, parser: *objects.Parser) Error!Dict {
    for (0..2) |_| _ = try parser.value();
    if (!parser.take("obj")) return error.Unreadable;
    const dict = (try parser.value()).asDict();
    if (!parser.take("stream")) return error.Unreadable;
    // The length of the stream of the cross reference is never indirect.
    var start = parser.pos;
    if (std.mem.startsWith(u8, parser.bytes[start..], "\r")) start += 1;
    if (std.mem.startsWith(u8, parser.bytes[start..], "\n")) start += 1;
    const length = dict.get("Length").asIndex();
    if (length > parser.bytes.len - start) return error.Unreadable;

    const filter = @import("pdf/filter/filter.zig");
    try rows(budget.allocator(), table, dict, try filter.decode(budget, dict, parser.bytes[start..][0..length]));
    return dict;
}

pub fn row(self: Widths) usize {
    return self.fields[0] + self.fields[1] + self.fields[2];
}

/// The field of the row, big endian; the kind left out is 1.
pub fn value(self: Widths, data: []const u8, field: usize) usize {
    var at: usize = 0;
    for (self.fields[0..field]) |width| at += width;
    var result: usize = @intFromBool(field == 0 and self.fields[0] == 0);
    for (data[at..][0..self.fields[field]]) |byte| result = result * 256 + byte;
    return result;
}

fn widthsOf(dict: Dict) Error!Widths {
    const listed = dict.get("W").asArray();
    if (listed.len != 3) return error.Unreadable;
    var result: Widths = .{ .fields = undefined };
    for (&result.fields, listed) |*field, width| {
        field.* = width.asIndex();
        if (field.* > 4) return error.Unreadable;
    }
    if (result.row() == 0) return error.Unreadable;
    return result;
}

fn rows(a: Allocator, table: *Table, dict: Dict, data: []const u8) Error!void {
    const widths = try widthsOf(dict);
    const size = [_]objects.Value{ .{ .number = 0 }, dict.get("Size") };
    const listed = dict.get("Index").asArray();
    const index: []const objects.Value = if (listed.len > 0) listed else &size;
    var at: usize = 0;
    var pair: usize = 0;
    while (pair + 1 < index.len) : (pair += 2) {
        const first = index[pair].asIndex();
        for (0..index[pair + 1].asIndex()) |i| {
            if (at + widths.row() > data.len) return;
            try entryOf(a, table, first + i, widths, data[at..][0..widths.row()]);
            at += widths.row();
        }
    }
}

fn entryOf(a: Allocator, table: *Table, number: usize, widths: Widths, data: []const u8) Error!void {
    const second = widths.value(data, 1);
    switch (widths.value(data, 0)) {
        1 => try table.add(a, number, .{ .offset = second }),
        2 => try table.add(a, number, .{ .packed_in = .{ .stream = @truncate(second), .index = @truncate(widths.value(data, 2)) } }),
        else => {},
    }
}
