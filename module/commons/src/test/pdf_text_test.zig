//! The text of a page: the operators, the fonts and the cells.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const cells = @import("pdf/cells.zig");
const text = @import("pdf/text.zig");
const builder = @import("pdf_builder.zig");

/// Each line as its cells, `left text`, apart by `|`.
fn written(a: Allocator, bytes: []const u8) ![]const u8 {
    var result: std.ArrayList(u8) = .empty;
    for (try text.read(a, bytes, "")) |line| {
        for (line.cells, 0..) |cell, i| {
            if (i > 0) try result.append(a, '|');
            try result.print(a, "{d} {s}", .{ cell.left, cell.text });
        }
        try result.append(a, '\n');
    }
    return result.items;
}

fn expectText(a: Allocator, content: []const u8, expected: []const u8) !void {
    try equalText(expected, try written(a, try builder.page(a, content, "", &.{})));
}

test "places the text by each operator" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    try expectText(a, "BT /F1 10 Tf 100 700 Td (one) Tj 0 -20 TD (two) Tj T* (three) Tj ET", "100 one\n100 two\n100 three\n");
    try expectText(a, "BT /F1 10 Tf 20 TL 1 0 0 1 50 700 Tm (one) ' 0 0 (two) \" ET", "50 one\n50 two\n");
    try expectText(a, "q 2 0 0 2 0 0 cm BT /F1 5 Tf 50 100 Td (big) Tj ET Q Q BT /F1 10 Tf 10 20 Td (small) Tj ET", "100 big\n10 small\n");
    // Character spacing, horizontal scale and rise move what follows.
    try expectText(a, "BT /F1 10 Tf 10 700 Td 40 Tc (a) Tj 0 Tc 200 Tz 2 Ts (b) Tj ET", "10 a|56 b\n");
    try expectText(a, "BT /F1 10 Tf 10 700 Td 50 Tw (a b) Tj ET", "10 a|68 b\n");
    try expectText(a, "BT /F1 10 Tf 10 700 Td [(A) -3000 (B) -250 (C)] TJ ET", "10 A|47 B C\n");
    try expectText(a, "BI /W 1 ID xx EI BT /F1 10 Tf 10 700 Td 0.5 w (after) Tj ET", "10 after\n");
    try expectText(a, "BI /W 1 ID never ends", "");
    try expectText(a, "", "");
}

test "starts a cell at the blank that leads it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A blank close before the text, and one far from it.
    try expectText(a, "BT /F1 10 Tf 57 700 Td ( ) Tj ET BT /F1 10 Tf 65 700 Td (led) Tj ET", "57 led\n");
    try expectText(a, "BT /F1 10 Tf 10 700 Td ( ) Tj ET BT /F1 10 Tf 65 700 Td (alone) Tj ET", "65 alone\n");
    // A blank right after the text before is between words, not the start of the cell.
    try expectText(a, "BT /F1 10 Tf 10 700 Td (ab cd) Tj ET", "10 ab cd\n");
    try expectText(a, "BT /F1 10 Tf 10 700 Td ( ) Tj ET", "");
    // Words apart by a small gap without a blank.
    try expectText(a, "BT /F1 10 Tf 10 700 Td [(ab) -200 (cd)] TJ ET", "10 ab cd\n");
    // Glyphs of a size that half overlaps are of one line.
    try expectText(a, "BT /F1 10 Tf 10 700 Td (a) Tj 100 3 Td (b) Tj ET", "10 a|110 b\n");
}

test "moves the page by the box and reads pages and forms" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const form = try builder.stream(a, "/Type /XObject /Subtype /Form /Matrix [1 0 0 1 0 -100]", "BT /F1 10 Tf 100 700 Td (inside) Tj ET");
    const own = try builder.stream(a, "/Subtype /Form /Resources << /Font << /F1 4 0 R >> >>", "BT /F1 10 Tf 100 500 Td (own) Tj ET");
    const image = try builder.stream(a, "/Subtype /Image", "xx");
    const resources = "/XObject << /Fm 6 0 R /Own 7 0 R /Im 8 0 R >>";
    const bytes = try builder.page(a, "/Fm Do /Own Do /Im Do", resources, &.{ form, own, image });
    try equalText("100 inside\n100 own\n", try written(a, bytes));
    // A form that draws itself stops at the depth of a loop.
    const loop = try builder.stream(a, "/Subtype /Form /Resources << /XObject << /Fm 6 0 R >> >>", "/Fm Do");
    try equalText("", try written(a, try builder.page(a, "/Fm Do", "/XObject << /Fm 6 0 R >>", &.{loop})));
}

fn document(a: Allocator, pages: []const u8, leaf: []const u8, more: []const []const u8) ![]const u8 {
    var bodies: std.ArrayList([]const u8) = .empty;
    try bodies.appendSlice(a, &.{ "<< /Type /Catalog /Pages 2 0 R >>", pages, leaf, builder.font });
    try bodies.appendSlice(a, more);
    return builder.build(a, bodies.items, .{});
}

test "reads the parts of the contents and inherits from the parents" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const pages = "<< /Kids [3 0 R] /MediaBox [10 0 610 800] /Resources << /Font << /F1 4 0 R >> >> >>";
    const parts = [_][]const u8{ try builder.stream(a, "", "BT /F1 10 Tf 100 700 Td"), try builder.stream(a, "", "(parts) Tj ET") };
    try equalText("90 parts\n", try written(a, try document(a, pages, "<< /Contents [5 0 R 6 0 R] >>", &parts)));
    try equalText("", try written(a, try document(a, pages, "<< >>", &.{})));
}

test "refuses a tree of pages that is not one" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const cycle = try document(a, "<< /Kids [2 0 R] >>", "<< >>", &.{});
    try refuses(error.Unreadable, text.read(a, cycle, ""));
    try refuses(error.Unreadable, text.read(a, try builder.build(a, &.{"<< /Type /Catalog >>"}, .{}), ""));
    var kids: std.ArrayList(u8) = .empty;
    for (0..501) |_| try kids.appendSlice(a, "3 0 R ");
    const many = try std.fmt.allocPrint(a, "<< /Kids [{s}] >>", .{kids.items});
    try refuses(error.Unreadable, text.read(a, try document(a, many, "<< >>", &.{}), ""));
}

test "refuses text placed at what is not a number" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // A number too long to hold is infinite, and zero times it is not a number.
    const huge: [400]u8 = @splat('9');
    const content = "BT /F1 10 Tf 1 0 0 1 " ++ huge ++ " 0 Tm (x) Tj ET";
    try refuses(error.Unreadable, text.read(a, try builder.page(a, content, "", &.{}), ""));
}

test "refuses text without its font" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "BT (x) Tj ET", "BT 10 Tf ET" }) |content| {
        try refuses(error.Unreadable, text.read(a, try builder.page(a, content, "", &.{}), ""));
    }
}

/// A page whose font `/F1` is the object 6, and `more` from 7 on.
fn withFont(a: Allocator, content: []const u8, font: []const u8, more: []const []const u8) ![]const u8 {
    var bodies: std.ArrayList([]const u8) = .empty;
    try bodies.appendSlice(a, &.{
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Kids [3 0 R] >>",
        "<< /Resources << /Font << /F1 6 0 R >> >> /Contents 5 0 R >>",
        builder.font,
        try builder.stream(a, "", content),
        font,
    });
    try bodies.appendSlice(a, more);
    return written(a, try builder.build(a, bodies.items, .{}));
}

test "shows the codes by the encoding of the font" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const content = "BT /F1 10 Tf 10 700 Td (\\200\\351AB\\001C) Tj ET";
    const plain = "<< /Subtype /Type1 /BaseFont /Times-Roman >>";
    try equalText("10 €éAB\x01C\n", try withFont(a, content, plain, &.{}));
    const differences = "<< /Subtype /TrueType /BaseFont /Arial-Bold /Encoding << /Differences [65 /bullet /uni0058 /unknownglyph /uniD800 300 /a] >> >>";
    try equalText("10 •X E\n", try withFont(a, "BT /F1 10 Tf 10 700 Td (ABDE) Tj ET", differences, &.{}));
}

test "measures by the widths of the font" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const content = "BT /F1 10 Tf 10 700 Td (aaaaaaaaaa) Tj 100 0 Td (b) Tj ET";
    const simple = "<< /Subtype /Type1 /BaseFont /X /FirstChar 97 /Widths [1000 7 0 R] >>";
    try equalText("10 aaaaaaaaaab\n", try withFont(a, content, simple, &.{"1000"}));
    const courier = "<< /Subtype /Type1 /BaseFont /Courier >>";
    try equalText("10 aaaaaaaaaa|110 b\n", try withFont(a, content, courier, &.{}));
    const scaled = "<< /Subtype /Type3 /FontMatrix [0.01 0 0 0.01 0 0] /FirstChar 97 /Widths [100 100] >>";
    try equalText("10 aaaaaaaaaab\n", try withFont(a, content, scaled, &.{}));
}

test "reads the composite fonts by their map" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const map = try builder.stream(a, "",
        \\begincmap 2 beginbfchar <0001> <0041> <0002> <> <0009> <D800> endbfchar
        \\3 beginbfrange <0003> <0004> <0042> <0005> <0006> [<0058>] <0008> <0007> <0041> endbfrange endcmap
    );
    const font = "<< /Subtype /Type0 /ToUnicode 7 0 R /DescendantFonts [8 0 R] >>";
    const descendant = "<< /DW 500 /W [1 [1000 1000] 3 6 500 9 8 100 20 70000 100 30 40] >>";
    const content = "BT /F1 10 Tf 10 700 Td <000100020003000400050006000700090001> Tj ET";
    try equalText("10 A|30 BCX|60 A\n", try withFont(a, content, font, &.{ map, descendant }));
    const bare = "<< /Subtype /Type0 /DescendantFonts [<< >>] >>";
    try equalText("", try withFont(a, content, bare, &.{}));
    try equalText("", try withFont(a, content, "<< /Subtype /Type0 >>", &.{}));
}

test "maps the codes of a simple font to their text" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const map = try builder.stream(a, "", "1 beginbfchar <41> <00660069> endbfchar 1 beginbfrange <42> <43> <0078> endbfrange");
    const font = "<< /Subtype /Type1 /BaseFont /Helvetica /ToUnicode 7 0 R >>";
    try equalText("10 fixyD\n", try withFont(a, "BT /F1 10 Tf 10 700 Td (ABCD) Tj ET", font, &.{map}));
}

test "names the glyphs" {
    const encoding = @import("pdf/encoding.zig");
    try equal(@as(?u21, 'a'), encoding.named("a"));
    try equal(@as(?u21, 0x58), encoding.named("uni0058"));
    try equal(@as(?u21, null), encoding.named("uniXXXX"));
    try equal(@as(?u21, 0x2022), encoding.named("bullet"));
    try equal(@as(?u21, null), encoding.named("nothing"));
    try equal(@as(u21, 0x20AC), encoding.winAnsi(0x80));
    try equal(@as(u21, 0xE9), encoding.winAnsi(0xE9));
    try equal(@as(u21, 'A'), encoding.winAnsi('A'));
}

test "says when there is no room for the map" {
    const source = "1 beginbfchar <41> <0066> endbfchar";
    const room = try std.testing.allocator.alloc(u8, 4096);
    defer std.testing.allocator.free(room);
    var refused: usize = 0;

    const cmap = @import("pdf/cmap.zig");

    const Budget = @import("pdf/budget.zig").Budget;
    for (0..room.len / 8) |size| {
        var short: std.heap.FixedBufferAllocator = .init(room[0 .. size * 8]);
        var arena: std.heap.ArenaAllocator = .init(short.allocator());
        var budget: Budget = .init(arena.allocator(), .{});
        if (cmap.parse(&budget, source)) |_| break else |_| refused += 1;
    }
    try equal(true, refused > 0);
}
