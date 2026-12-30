//! The cross reference: tables and streams, followed from the end of the file; the newest entry of an object wins.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget.zig").Budget;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Error = objects.Error;
const Parser = objects.Parser;

/// An object inside an object stream: the number of the stream, and its place among the objects there.
pub const Packed = struct { stream: u32, index: u32 };
/// Where an object is: at a byte of the file, or inside an object stream.
pub const Entry = union(enum) { offset: usize, packed_in: Packed };

/// Where each object in use is, by its number. The sections are read from the newest: an entry already there stays.
pub const Table = struct {
    entries: std.array_hash_map.Auto(u32, Entry) = .empty,
    /// That of the newest section.
    trailer: Dict = .{},

    fn add(self: *Table, a: Allocator, number: usize, entry: Entry) Allocator.Error!void {
        const slot = try self.entries.getOrPut(a, @truncate(number));
        if (!slot.found_existing) slot.value_ptr.* = entry;
    }
};

/// More sections than this, one for each time the document was changed, are not of a document of a bank.
const sections_max = 64;

/// Reads the sections into `table`.
const Reader = struct {
    budget: *Budget,
    a: Allocator,
    bytes: []const u8,
    table: Table = .{},
    /// Where the sections read start: one that comes again is a loop.
    seen: std.array_hash_map.Auto(usize, void) = .empty,

    /// The trailer of the section at `offset`.
    fn section(self: *Reader, offset: usize) Error!Dict {
        if (offset >= self.bytes.len or (try self.seen.getOrPut(self.a, offset)).found_existing) return error.Unreadable;
        var parser: Parser = .{ .a = self.a, .bytes = self.bytes, .pos = offset };
        const trailer = if (parser.take("xref"))
            try classic(self.a, &self.table, &parser)
        else
            try stream(self.budget, &self.table, &parser);
        // Sections that start apart may still go over the same bytes.
        try self.budget.spend(parser.pos - offset);
        return trailer;
    }
};

pub fn read(budget: *Budget, bytes: []const u8) Error!Table {
    const a = budget.allocator();
    var reader: Reader = .{ .budget = budget, .a = a, .bytes = bytes };
    const at = std.mem.findLast(u8, bytes, "startxref") orelse return error.Unreadable;
    var parser: Parser = .{ .a = a, .bytes = bytes, .pos = at + "startxref".len };
    var next = (try parser.value()).asIndex();
    for (0..sections_max) |section_count| {
        const trailer = try reader.section(next);
        if (section_count == 0) reader.table.trailer = trailer;
        // A hybrid file keeps in a stream the objects hidden from old readers.
        const hidden = trailer.get("XRefStm").asIndex();
        if (hidden != 0) _ = try reader.section(hidden);
        next = trailer.get("Prev").asIndex();
        if (next == 0) return reader.table;
    }
    return error.Unreadable;
}

fn classic(a: Allocator, table: *Table, parser: *Parser) Error!Dict {
    while (!parser.take("trailer")) {
        const first = (try parser.value()).asIndex();
        const count = (try parser.value()).asIndex();
        for (0..count) |i| {
            const offset = (try parser.value()).asIndex();
            _ = try parser.value();
            const used = parser.take("n");
            if (!used and !parser.take("f")) return error.Unreadable;
            if (used) try table.add(a, first + i, .{ .offset = offset });
        }
    }
    return (try parser.value()).asDict();
}

fn stream(budget: *Budget, table: *Table, parser: *Parser) Error!Dict {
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

    const filter = @import("pdf/filter.zig");
    try rows(budget.allocator(), table, dict, try filter.decode(budget, dict, parser.bytes[start..][0..length]));
    return dict;
}

/// How many bytes each of the three fields of a row of a cross reference stream has: the kind of the entry and two
/// numbers, whose meaning depends on it.
const Widths = struct {
    fields: [3]usize,

    fn row(self: Widths) usize {
        return self.fields[0] + self.fields[1] + self.fields[2];
    }

    /// The field of the row, big endian; the kind left out is 1.
    fn value(self: Widths, data: []const u8, field: usize) usize {
        var at: usize = 0;
        for (self.fields[0..field]) |width| at += width;
        var result: usize = @intFromBool(field == 0 and self.fields[0] == 0);
        for (data[at..][0..self.fields[field]]) |byte| result = result * 256 + byte;
        return result;
    }
};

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
