//! What a document may spend: small files that ask for much more than their size, and those that don't.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const text = @import("pdf/text.zig");
const builder = @import("pdf_builder.zig");

const small: text.Limits = .{ .memory = 1 << 20, .work = 1 << 20 };

fn repeated(a: Allocator, piece: []const u8, times: usize) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    for (0..times) |_| try result.appendSlice(a, piece);
    return result.items;
}

fn expectRefused(a: Allocator, bytes: []const u8) !void {
    try refuses(error.Unreadable, text.readWithin(a, bytes, "", small));
}

/// A page that shows "x" in the font `/F1`, the object 6.
fn withFont(a: Allocator, content: []const u8, font: []const u8, more: []const []const u8) ![]const u8 {
    const bodies = [_][]const u8{
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Kids [3 0 R] >>",
        "<< /Resources << /Font << /F1 6 0 R /F2 << /Subtype /Type1 >> >> >> /Contents 5 0 R >>",
        builder.font,
        try builder.stream(a, "", content),
        font,
    };
    return builder.build(a, try std.mem.concat(a, []const u8, &.{ &bodies, more }), .{});
}

const shown = "BT /F1 10 Tf 10 700 Td (x) Tj ET ";

test "spends the memory asked, and gives back only what was not taken" {
    var room: [256]u8 align(8) = undefined;
    var fixed: std.heap.FixedBufferAllocator = .init(&room);

    const Budget = @import("pdf/budget.zig").Budget;
    var budget: Budget = .init(fixed.allocator(), .{ .memory = 100, .work = 10 });
    const a = budget.allocator();
    const first = try a.alloc(u8, 40);
    try equal(60, budget.memory);
    try equal(true, a.resize(first, 50));
    try equal(50, budget.memory);
    const second = try a.alloc(u8, 10);
    // Not the last one: the child doesn't grow it.
    try equal(false, a.resize(first.ptr[0..50], 60));
    try equal(null, a.remap(first.ptr[0..50], 60));
    try equal(40, budget.memory);
    try equal(second.ptr, a.remap(second, 20).?.ptr);
    a.free(second.ptr[0..20]);
    try equal(30, budget.memory);
    try equal(false, budget.exhausted);
    try equal(false, a.resize(first.ptr[0..50], 100));
    try refuses(error.OutOfMemory, a.alloc(u8, 31));
    try equal(true, budget.exhausted);
    try budget.spend(10);
    try refuses(error.Unreadable, budget.spend(1));
}

test "the system without memory is not a broken document" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const bytes = try builder.page(arena.allocator(), shown, "", &.{});
    var room: [512]u8 = undefined;
    var short: std.heap.FixedBufferAllocator = .init(&room);
    try refuses(error.OutOfMemory, text.read(short.allocator(), bytes, ""));
    try refuses(error.Unreadable, text.readWithin(arena.allocator(), bytes, "", .{ .memory = 512 }));
}

test "refuses contents that multiply" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Forms that draw themselves many times: 30 to the 8th.
    const form = try builder.stream(a, "/Subtype /Form /Resources << /XObject << /Fm 6 0 R >> >>", try repeated(a, "/Fm Do ", 30));
    try expectRefused(a, try builder.page(a, "/Fm Do", "/XObject << /Fm 6 0 R >>", &.{form}));
    // The states kept and never taken back.
    try expectRefused(a, try builder.page(a, try repeated(a, "q ", 20_000), "", &.{}));
    // The operands of no operator.
    try expectRefused(a, try builder.page(a, try repeated(a, "0 ", 50_000), "", &.{}));
    // One stream many times over.
    const contents = try std.fmt.allocPrint(a, "<< /Contents [{s}] >>", .{try repeated(a, "4 0 R ", 3000)});
    const bodies = [_][]const u8{ "<< /Pages 2 0 R >>", "<< /Kids [3 0 R] >>", contents, try builder.stream(a, "", try repeated(a, "%", 2000)) };
    try expectRefused(a, try builder.build(a, &bodies, .{}));
}

test "refuses fonts whose tables multiply" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const map = try std.fmt.allocPrint(a, "{s} endbfrange", .{try repeated(a, "<0000> <FFFF> [] ", 100)});
    try expectRefused(a, try withFont(a, shown, "<< /Subtype /Type0 /ToUnicode 7 0 R >>", &.{try builder.stream(a, "", map)}));
    const widths = try std.fmt.allocPrint(a, "<< /W [{s}] >>", .{try repeated(a, "0 255 500 ", 5000)});
    try expectRefused(a, try withFont(a, shown, "<< /Subtype /Type0 /DescendantFonts [7 0 R] >>", &.{widths}));
    // A code whose text is longer than the standard lets it be.
    const long = try std.fmt.allocPrint(a, "<41> <{s}> endbfchar", .{try repeated(a, "0020", 300)});
    try expectRefused(a, try withFont(a, shown, "<< /Subtype /Type1 /ToUnicode 7 0 R >>", &.{try builder.stream(a, "", long)}));
}

test "loads once the font that a page takes many times" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const map = try std.fmt.allocPrint(a, "<78> <0079> {s} endbfchar", .{try repeated(a, "<01> <0041> ", 500)});
    const content = try std.fmt.allocPrint(a, "{s}{s}/F2 10 Tf (z) Tj", .{ try repeated(a, "/F1 10 Tf ", 300), shown });
    const bytes = try withFont(a, content, "<< /Subtype /Type1 /ToUnicode 7 0 R >>", &.{try builder.stream(a, "", map)});
    const lines = try text.readWithin(a, bytes, "", small);
    try equalText("yz", try lines[0].text(a));
}
