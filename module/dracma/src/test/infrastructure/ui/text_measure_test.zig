//! Values of Liberation Sans at 32 px, where a font unit is 1/64 px: A advances 1366, A V kerns −152.
const std = @import("std");
const equal = std.testing.expectEqual;

const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const measures = @import("infrastructure/ui/gfx/text/measure.zig");

/// 2048 / 64 = 32 px, so a font unit is 1/64 px.
const style: measures.Style = .{ .font = @enumFromInt(0), .size = 2048, .scale = 120 };

test "the width of a line" {
    const font: fonts.Font = try .parse(embedded.regular);
    try equal(@as(i32, 0), try measures.measure(&font, style, ""));
    try equal(@as(i32, 22), try measures.measure(&font, style, "A"));
    const v = (try font.metrics(font.glyphIndex('V'))).advance;
    try equal(measures.pixelsUp(1366 + @as(i64, v) - 152), try measures.measure(&font, style, "AV"));
    try equal(@as(i32, 43), try measures.measure(&font, style, "AA")); // 2732 → 42.7
    try equal(try measures.measure(&font, style, "A A"), try measures.measure(&font, style, "A\tA"));
}

test "twice the scale is twice the width, but for rounding" {
    const font: fonts.Font = try .parse(embedded.regular);
    const double: measures.Style = .{ .font = style.font, .size = style.size, .scale = 240 };
    for ([_][]const u8{ "Ação R$ 1.234,56", "Saldo do mês", "WWWW", "il1" }) |text| {
        const single = try measures.measure(&font, style, text);
        const twice = try measures.measure(&font, double, text);
        try std.testing.expect(@abs(twice - 2 * single) <= 1);
    }
}

test "line metrics are rounded out" {
    const font: fonts.Font = try .parse(embedded.regular);
    // 1854 / 64 = 28.97, 434 / 64 = 6.78, 67 / 64 = 1.05.
    try equal(measures.LineMetrics{ .ascent = 29, .descent = 7, .height = 38 }, measures.lineMetrics(&font, style));
}

test "a size past what the rasterizer draws measures as the largest" {
    const huge: measures.Style = .{ .font = style.font, .size = 65535, .scale = 65535 };
    try equal(@as(i64, 1024 * 64), measures.pixelSize(huge));
    try equal(@as(i64, 2048), measures.pixelSize(style));
}

test "UTF-8: accents, and bytes that are not text become U+FFFD" {
    const cases = [_]struct { []const u8, []const u21 }{
        .{ "Ação", &.{ 'A', 0xE7, 0xE3, 'o' } },
        .{ "a\xFFb", &.{ 'a', measures.replacement, 'b' } },
        .{ "a\xC3", &.{ 'a', measures.replacement } },
        .{ "\xC3(", &.{ measures.replacement, '(' } },
        .{ "\xED\xA0\x80", &.{ measures.replacement, measures.replacement, measures.replacement } },
        .{ "a\u{303}", &.{ 'a', 0x303 } },
    };
    for (cases) |case| {
        var decoded: [8]u21 = undefined;
        var count: usize = 0;
        var index: usize = 0;
        while (index < case[0].len) : (count += 1) decoded[count] = measures.next(case[0], &index);
        try std.testing.expectEqualSlices(u21, case[1], decoded[0..count]);
    }
}

test "a tab draws as a space; what the font lacks, as .notdef" {
    const font: fonts.Font = try .parse(embedded.regular);
    try equal(font.glyphIndex(' '), measures.glyphOf(&font, '\t'));
    try equal(@as(u16, 0), measures.glyphOf(&font, 0x1F600));
    try equal(@as(u16, 36), measures.glyphOf(&font, 'A'));
}
