//! Invented documents of every bank, in the geometry of real ones, read from the file to the lines: `name.pdf` (or `.csv`)
//! says what `name.expected` does.
const std = @import("std");
const Allocator = std.mem.Allocator;
const gpa = std.testing.allocator;

const documents = @import("domain/importing/document.zig");
const date = @import("domain/shared/date.zig");

const months = [_][]const u8{ "2026-07", "2026-08", "2026-09", "2026-10" };
const later = [_][]const u8{ "2026-11", "2026-12", "2027-01", "2027-02" };
const invoiced = [_][]const u8{ "2026-10", "2026-11", "2026-12", "2027-01" };

fn day(out: *std.Io.Writer, value: ?date.Date) !void {
    const found = value orelse return out.writeAll("-");
    try out.print("{d}-{d:0>2}-{d:0>2}", .{ found.year, found.month, found.day });
}

/// The document as the `.expected` files write it.
fn written(a: Allocator, document: documents.Document) ![]const u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    const w = &out.writer;
    try w.print("{t} {t} {s} ", .{ document.issuer, document.kind, if (document.account) |*number| @as([]const u8, number) else "-" });
    try day(w, document.from);
    try w.writeAll(" ");
    try day(w, document.to);
    try w.print(" {d} ", .{document.declared.cents});
    try day(w, document.closing);
    try w.writeAll(" ");
    try day(w, document.due);
    try w.writeAll("\n");
    for (document.lines) |line| {
        try day(w, line.date);
        try w.print("|{d}|{s}\n", .{ line.amount.cents, line.name });
    }
    return out.written();
}

fn expectRead(bytes: []const u8, expected: []const u8) !void {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const reader = @import("infrastructure/importing/reader.zig");
    const document = (try reader.read(a, bytes, null)).done;
    try std.testing.expectEqualStrings(expected, try written(a, document));
    try std.testing.expectEqual(document.declared.cents, document.total().cents);
}

fn expectAll(comptime prefix: []const u8, comptime extension: []const u8, comptime found: []const []const u8) !void {
    inline for (found) |month| {
        const name = "../../fixtures/" ++ prefix ++ month;
        try expectRead(@embedFile(name ++ extension), @embedFile(name ++ ".expected"));
    }
}

test "reads the statements of every bank" {
    try expectAll("btg-statement-", ".pdf", &months);
    try expectAll("sicoob-statement-", ".pdf", &months);
    try expectAll("flash-statement-", ".csv", &months);
    try expectAll("santander-consolidated-", ".pdf", &months);
    try expectAll("santander-statement-", ".pdf", &later);
}

test "reads the invoices of the cards" {
    try expectAll("btg-invoice-", ".pdf", &invoiced);
    try expectAll("santander-invoice-", ".pdf", &invoiced);
}
