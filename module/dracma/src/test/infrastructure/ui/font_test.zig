//! The expected values of Liberation Sans come from a reading of the file apart from this code (a Python script with
//! `struct`, run when the font was added).
const std = @import("std");
const equal = std.testing.expectEqual;

const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const Font = fonts.Font;
const sfnt = @import("support/sfnt.zig");

test "Liberation Sans: metrics of the font" {
    for ([_][]const u8{ embedded.regular, embedded.bold }) |data| {
        const font: Font = try .parse(data);
        try equal(@as(u16, 2048), font.units_per_em);
        try equal(@as(u16, 2620), font.glyph_count);
        try equal(@as(i16, 1854), font.ascender);
        try equal(@as(i16, -434), font.descender);
        try equal(@as(i16, 67), font.line_gap);
    }
}

test "Liberation Sans: glyphs of code points" {
    const font: Font = try .parse(embedded.regular);
    const cases = [_]struct { u21, u16 }{
        .{ 'A', 36 },    .{ 0xE7, 169 },   .{ 0xE3, 165 },  .{ 'R', 53 },     .{ '$', 7 },     .{ ',', 15 },
        .{ '.', 17 },    .{ ' ', 3 },      .{ 0xA0, 98 },   .{ 0x2026, 2031 }, .{ 0x1F59, 1844 }, .{ 0x20AC, 2088 },
        .{ 0x2123, 0 },  .{ 0x80, 0 },     .{ 0x1F600, 0 }, .{ 0x10, 0 },
    };
    for (cases) |case| try equal(case[1], font.glyphIndex(case[0]));
}

test "Liberation Sans: advances, kerning and boxes" {
    const font: Font = try .parse(embedded.regular);
    try equal(fonts.HMetrics{ .advance = 1366, .left_bearing = 4 }, try font.metrics(36));
    try equal(fonts.HMetrics{ .advance = 1140, .left_bearing = 86 }, try font.metrics(2619));
    try std.testing.expectError(error.InvalidFont, font.metrics(2620));
    try equal(@as(i16, -152), font.kerning(36, 57));
    try equal(@as(i16, -227), font.kerning(font.glyphIndex('T'), font.glyphIndex('o')));
    try equal(@as(i16, 0), font.kerning(36, 37));
    try equal(fonts.Box{ .x_min = 4, .y_min = 0, .x_max = 1362, .y_max = 1409 }, (try font.box(36)).?);
    try equal(@as(?fonts.Box, null), try font.box(3));
}

test "the directory: versions, tables left out and cut short" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    _ = try Font.parse((sfnt.Font{ .version = 0x74727565 }).build(a));
    try std.testing.expectError(error.UnsupportedFont, Font.parse((sfnt.Font{ .version = 0x4F54544F }).build(a)));
    try std.testing.expectError(error.InvalidFont, Font.parse((sfnt.Font{ .version = 0x00020000 }).build(a)));
    try std.testing.expectError(error.InvalidFont, Font.parse((sfnt.Font{ .without = "glyf" }).build(a)));
    try std.testing.expectError(error.InvalidFont, Font.parse(""));
    const whole = (sfnt.Font{}).build(a);
    for (0..whole.len) |n| try std.testing.expectError(error.InvalidFont, Font.parse(whole[0..n]));
}

test "head, hhea and hmtx out of range" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const invalid = [_]sfnt.Font{
        .{ .units_per_em = 8 },
        .{ .units_per_em = 20000 },
        .{ .long_metrics = 0 },
        .{ .long_metrics = 2 },
        .{ .loca_format = 2 },
    };
    for (invalid) |made| try std.testing.expectError(error.InvalidFont, Font.parse(made.build(a)));
}

test "glyphs past the long metrics, a short loca, and a font with no kern" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const square = sfnt.simple(a, &.{&.{ .{ .x = 0, .y = 0 }, .{ .x = 100, .y = 0 }, .{ .x = 100, .y = 100 } }});
    const font: Font = try .parse((sfnt.Font{ .glyphs = &.{ &.{}, square, square }, .long_metrics = 1 }).build(a));
    try equal(fonts.HMetrics{ .advance = 500, .left_bearing = 0 }, try font.metrics(0));
    try equal(fonts.HMetrics{ .advance = 500, .left_bearing = 2 }, try font.metrics(2));
    try equal(@as(u16, 1), font.glyphIndex('A'));
    try equal(@as(i16, 0), font.kerning(1, 2));
    try equal(fonts.Box{ .x_min = 0, .y_min = 0, .x_max = 100, .y_max = 100 }, (try font.box(1)).?);
}

test "a glyph the cmap names past the last one, or a cmap cut short, is .notdef" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const far = sfnt.cmap(a, &.{.{ .platform = 3, .encoding = 1, .subtable = sfnt.format4(a, &.{
        .{ .start = 'A', .end = 'A', .delta = 500 -% @as(u16, 'A') },
        .{ .start = 0xFFFF, .end = 0xFFFF, .delta = 1 },
    }) }});
    const font: Font = try .parse((sfnt.Font{ .cmap = far }).build(a));
    try equal(@as(u16, 0), font.glyphIndex('A'));
    const short = sfnt.cmap(a, &.{.{ .platform = 3, .encoding = 1, .subtable = &.{ 0, 4, 0, 0, 0, 0, 0, 40 } }});
    const cut: Font = try .parse((sfnt.Font{ .cmap = short }).build(a));
    try equal(@as(u16, 0), cut.glyphIndex('A'));
}
