//! Finding the objects of a document: tables and streams of the cross reference, object streams and what is broken.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const pdf = @import("pdf.zig");
const budgets = @import("pdf/budget/types.zig");
const documents = @import("pdf/document/types.zig");
const builder = @import("pdf_builder.zig");

fn textOf(a: Allocator, bytes: []const u8) ![]const u8 {
    const lines = try pdf.read(a, bytes, "");
    var result: std.ArrayList(u8) = .empty;
    for (lines) |line| {
        try result.appendSlice(a, try line.text(a));
        try result.append(a, '\n');
    }
    return result.items;
}

fn budgetOf(a: Allocator) !*budgets.Budget {
    const budget = try a.create(budgets.Budget);
    budget.* = .init(a, .{});
    return budget;
}

const hello = "BT /F1 10 Tf 100 700 Td (Hello) Tj ET";

/// The same page with the catalogue and the pages inside an object stream, found by a stream of cross reference.
fn packedDocument(a: Allocator, index: []const u8) ![]const u8 {
    const catalogue = "<< /Type /Catalog /Pages 2 0 R >>";
    const pages = "<< /Type /Pages /Kids [3 0 R] /Count 1 >>";
    const header = try std.fmt.allocPrint(a, "1 0 2 {d} ", .{catalogue.len + 1});
    const inside = try std.fmt.allocPrint(a, "{s}{s} {s}", .{ header, catalogue, pages });
    const bodies = [_][]const u8{
        "<< /Type /Page /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>",
        builder.font,
        try builder.stream(a, "", hello),
        try builder.stream(a, try std.fmt.allocPrint(a, "/Type /ObjStm /N 2 /First {d}", .{header.len}), inside),
    };
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "%PDF-1.7\n");
    var offsets: [4]usize = undefined;
    for (bodies, &offsets, 3..) |body, *offset, number| {
        offset.* = out.items.len;
        try out.print(a, "{d} 0 obj\n{s}\nendobj\n", .{ number, body });
    }
    // Kind, two bytes of offset or stream, and one of index.
    var rows: std.ArrayList(u8) = .empty;
    try rows.appendSlice(a, &.{ 0, 0, 0, 0, 2, 0, 6, 0, 2, 0, 6, 1 });
    for (offsets) |offset| try rows.appendSlice(a, &.{ 1, @intCast(offset >> 8), @truncate(offset), 0 });
    const table = out.items.len;
    const digits = try std.fmt.allocPrint(a, "{x}>", .{rows.items});
    const dict = try std.fmt.allocPrint(a, "/Type /XRef /W [1 2 1] /Root 1 0 R /Filter /ASCIIHexDecode {s}", .{index});
    try out.print(a, "7 0 obj\n{s}\nendobj\nstartxref\n{d}\n%%EOF", .{ try builder.stream(a, dict, digits), table });
    return out.items;
}

test "reads objects packed in a stream" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try equalText("Hello\n", try textOf(a, try packedDocument(a, "/Size 7")));
    try equalText("Hello\n", try textOf(a, try packedDocument(a, "/Index [0 7 9]")));
    // Rows that the stream doesn't have are not there.
    try equalText("Hello\n", try textOf(a, try packedDocument(a, "/Index [0 9]")));
}

test "decodes an object stream once for all of its objects" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var file = try documents.File.open(try budgetOf(a), try packedDocument(a, "/Size 7"), "");
    try equalText("Catalog", (try file.resolve(.{ .ref = .{ .number = 1 } })).asDict().get("Type").asName());
    const left = file.budget.work;
    try equalText("Pages", (try file.resolve(.{ .ref = .{ .number = 2 } })).asDict().get("Type").asName());
    try equal(1, file.holders.count());
    // Only the object itself is read, not the stream again.
    try std.testing.expect(left - file.budget.work < 45);
}

/// A document whose last section is `tail`, after the body; `{at}` of it is where it starts.
fn sectioned(a: Allocator, tail: []const u8) ![]const u8 {
    const whole = try builder.page(a, hello, "", &.{});
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, whole);
    try out.appendSlice(a, "\n");
    const at = out.items.len;
    const found = std.mem.findLast(u8, whole, "\nxref\n").? + 1;
    const first = try std.mem.replaceOwned(u8, a, tail, "{first}", try std.fmt.allocPrint(a, "{d}", .{found}));
    try out.appendSlice(a, try std.mem.replaceOwned(u8, a, first, "{at}", try std.fmt.allocPrint(a, "{d}", .{at})));
    return out.items;
}

test "follows the sections before the last" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const updated = "xref\n1 1\n0000000009 00000 n\ntrailer\n<< /Root 1 0 R /Prev {first} >>\nstartxref\n{at}\n";
    try equalText("Hello\n", try textOf(a, try sectioned(a, updated)));
    const hybrid = "xref\n1 1\n0000000009 00000 n\ntrailer\n<< /Root 1 0 R /XRefStm {first} >>\nstartxref\n{at}\n";
    try equalText("Hello\n", try textOf(a, try sectioned(a, hybrid)));
}

test "refuses a cross reference that is broken" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{
        "nothing at all",
        "startxref\n999",
        "7 0 foo << >> startxref\n0",
        "xref\n0 1\n0 0 x\ntrailer\n<<>>\nstartxref\n0",
        "xref\n0 0\ntrailer\n<< /Prev 0 /XRefStm 999 >>\nstartxref\n0",
        "1 0 obj << >> startxref\n0",
        "1 0 obj << /Length 999 >> stream\nx\nstartxref\n0",
        "1 0 obj << /Length 0 /W [1 1] >> stream\r\n\nstartxref\n0",
        "1 0 obj << /Length 0 /W [1 9 1] >> stream\n\nstartxref\n0",
        "1 0 obj << /Length 0 /W [0 0 0] >> stream\n\nstartxref\n0",
        "xref\n0 0\ntrailer\n<< /Root 1 0 R >>\nstartxref\n0",
        "xref\n0 0\ntrailer\n<< /Prev 1 >>\nstartxref\n0",
    }) |source| {
        try refuses(error.Unreadable, pdf.read(a, source, ""));
    }
    const loop = try sectioned(a, "xref\n0 0\ntrailer\n<< /Root 1 0 R /Prev {at} >>\nstartxref\n{at}\n");
    try refuses(error.Unreadable, pdf.read(a, loop, ""));
}

test "skips the entries free and of kinds unknown" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const free = try builder.build(a, &.{"<< >>"}, .{});
    var file = try documents.File.open(try budgetOf(a), free, "");
    try equal(.null, try file.resolve(.{ .ref = .{ .number = 9 } }));
    try equal(true, (try file.resolve(.{ .boolean = true })).boolean);
    const rows = "1 0 obj << /Length 2 /W [0 1 0] /Size 2 >> stream\n\x09\x00\nendstream startxref\n0";
    const streamed = try documents.File.open(try budgetOf(a), rows, "");
    try equal(2, streamed.table.entries.count());
}

test "refuses objects that are not what they claim" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const bytes = try builder.build(a, &.{
        "<< /Length 2 0 R >>\nstream\nx\nendstream",
        "<< /Length 1 0 R >>\nstream\nx\nendstream",
        "<< /Length 999999 >>\nstream\nx",
        "(a string)",
    }, .{});
    var file = try documents.File.open(try budgetOf(a), bytes, "");
    try refuses(error.Unreadable, file.resolve(.{ .ref = .{ .number = 1 } }));
    try refuses(error.Unreadable, file.resolve(.{ .ref = .{ .number = 3 } }));
    try refuses(error.Unreadable, file.content(.{ .ref = .{ .number = 4 } }));
    const broken = "xref\n0 2\n0000000000 65535 f\n0000000000 00000 n\ntrailer\n<<>>\nstartxref\n0";
    var other = try documents.File.open(try budgetOf(a), broken, "");
    try refuses(error.Unreadable, other.resolve(.{ .ref = .{ .number = 1 } }));
    const outside = "xref\n0 2\n0000000000 65535 f\n0000009999 00000 n\ntrailer\n<<>>\nstartxref\n0";
    var third = try documents.File.open(try budgetOf(a), outside, "");
    try refuses(error.Unreadable, third.resolve(.{ .ref = .{ .number = 1 } }));
}

test "refuses an object stream that points outside itself" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // The index past the objects of the stream, up to the greatest there is, and the place of the object past its bytes.
    const last = std.math.maxInt(u32);
    for ([_]struct { []const u8, u32 }{
        .{ "/N 1 /First 999", 0 }, .{ "/N 1 /First 4", 0 },    .{ "/First 6", 0 },
        .{ "/N 1 /First 6", 1 },   .{ "/N 1 /First 6", last }, .{ "/N 4294967295 /First 6", last - 1 },
    }) |case| {
        const holder = try builder.stream(a, case[0], "1 999 ");
        const bytes = try builder.build(a, &.{holder}, .{});
        var file = try documents.File.open(try budgetOf(a), bytes, "");
        try file.table.entries.put(a, 2, .{ .packed_in = .{ .stream = 1, .index = case[1] } });
        try refuses(error.Unreadable, file.resolve(.{ .ref = .{ .number = 2 } }));
    }
}

test "takes any end of line after the word of a stream" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "\r\n", "\r", "\n" }) |end| {
        const body = try std.fmt.allocPrint(a, "<< /Length 2 >>\nstream{s}ok\nendstream", .{end});
        var file = try documents.File.open(try budgetOf(a), try builder.build(a, &.{body}, .{}), "");
        try equalText("ok", try file.content(.{ .ref = .{ .number = 1 } }));
        const rows = try std.fmt.allocPrint(a, "1 0 obj << /Length 2 /W [0 1 0] /Size 2 >> stream{s}\x09\x00\nendstream startxref\n0", .{end});
        const streamed = try documents.File.open(try budgetOf(a), rows, "");
        try equal(2, streamed.table.entries.count());
    }
}
