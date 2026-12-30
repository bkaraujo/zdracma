//! The cross reference: tables and streams, followed from the end of the file; the newest entry of an object wins.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Budget = @import("pdf/budget/types.zig").Budget;
const objects = @import("pdf/object/types.zig");
const Dict = objects.Dict;
const Error = objects.Error;
const Parser = objects.Parser;
const types = @import("pdf/xref/types.zig");
const Reader = types.Reader;
const Table = types.Table;

/// More sections than this, one for each time the document was changed, are not of a document of a bank.
const sections_max = 64;

pub fn add(self: *Table, a: Allocator, number: usize, entry: types.Entry) Allocator.Error!void {
    const slot = try self.entries.getOrPut(a, @truncate(number));
    if (!slot.found_existing) slot.value_ptr.* = entry;
}

/// The trailer of the section at `offset`.
pub fn section(self: *Reader, offset: usize) Error!Dict {
    if (offset >= self.bytes.len or (try self.seen.getOrPut(self.a, offset)).found_existing) return error.Unreadable;
    var parser: Parser = .{ .a = self.a, .bytes = self.bytes, .pos = offset };

    const stream = @import("pdf/xref/stream.zig");
    const trailer = if (parser.take("xref"))
        try classic(self.a, &self.table, &parser)
    else
        try stream.read(self.budget, &self.table, &parser);
    // Sections that start apart may still go over the same bytes.
    try self.budget.spend(parser.pos - offset);
    return trailer;
}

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
