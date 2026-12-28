//! Most cases use a made-up font at a size where a font unit is 1/64 px: "A" (glyph 1, box 400 × 700) advances 510,
//! "." (glyph 2, box 100 × 100) 520, a space (glyph 3) 530 and a no-break space (glyph 4) 540; ascender 800,
//! descender −200, line gap 50, so lines are 13 + 4 + 1 = 18 px. It has no "…", so its ellipsis is "...", 1560 wide.
const std = @import("std");
const equal = std.testing.expectEqual;

const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const layouts = @import("infrastructure/ui/gfx/text/layout.zig");
const Laid = layouts.Laid;
const Options = layouts.Options;
const Placed = layouts.Placed;
const measures = @import("infrastructure/ui/gfx/text/measure.zig");
const sfnt = @import("support/sfnt.zig");

/// 1000 / 64 px: a unit of the made-up font is 1/64 px.
const made_style: measures.Style = .{ .font = @enumFromInt(0), .size = 1000, .scale = 120 };
/// 2048 / 64 = 32 px: the same for Liberation Sans.
const liberation_style: measures.Style = .{ .font = @enumFromInt(0), .size = 2048, .scale = 120 };

fn square(arena: std.mem.Allocator, width: i16, height: i16) []const u8 {
    return sfnt.simple(arena, &.{&.{ .{ .x = 0, .y = 0 }, .{ .x = width, .y = 0 }, .{ .x = width, .y = height }, .{ .x = 0, .y = height } }});
}

fn madeUp(arena: std.mem.Allocator) !fonts.Font {
    const segments = [_]sfnt.Segment{
        .{ .start = ' ', .end = ' ', .delta = 3 -% @as(u16, ' ') },
        .{ .start = '.', .end = '.', .delta = 2 -% @as(u16, '.') },
        .{ .start = 'A', .end = 'A', .delta = 1 -% @as(u16, 'A') },
        .{ .start = 0xA0, .end = 0xA0, .delta = 4 -% @as(u16, 0xA0) },
        .{ .start = 0xFFFF, .end = 0xFFFF, .delta = 1 },
    };
    const map = sfnt.cmap(arena, &.{.{ .platform = 3, .encoding = 1, .subtable = sfnt.format4(arena, &segments) }});
    const glyphs = [_][]const u8{ &.{}, square(arena, 400, 700), square(arena, 100, 100), &.{}, &.{} };
    return .parse((sfnt.Font{ .glyphs = &glyphs, .cmap = map }).build(arena));
}

const Fixture = struct {
    arena: std.heap.ArenaAllocator,
    font: fonts.Font,

    fn init() !*Fixture {
        const self = try std.testing.allocator.create(Fixture);
        self.arena = .init(std.testing.allocator);
        self.font = try madeUp(self.arena.allocator());
        return self;
    }

    fn deinit(self: *Fixture) void {
        self.arena.deinit();
        std.testing.allocator.destroy(self);
    }

    fn lay(self: *Fixture, text: []const u8, options: Options) !Laid {
        return layouts.layout(self.arena.allocator(), &self.font, made_style, text, options);
    }

    /// The glyphs of each line, by their baselines, as text: "A" for glyph 1, "." for 2.
    fn lines(self: *Fixture, laid: Laid) ![]const []const u8 {
        const a = self.arena.allocator();
        var out: std.ArrayList([]const u8) = .empty;
        for (0..laid.lines) |n| {
            var line: std.ArrayList(u8) = .empty;
            for (laid.glyphs) |placed| {
                if (placed.y == 13 + 18 * @as(i32, @intCast(n))) try line.append(a, if (placed.glyph == 1) 'A' else '.');
            }
            try out.append(a, line.items);
        }
        return out.items;
    }

    fn expectLines(self: *Fixture, expected: []const []const u8, text: []const u8, options: Options) !void {
        const laid = try self.lay(text, options);
        const got = try self.lines(laid);
        try equal(expected.len, got.len);
        for (expected, got) |want, have| try std.testing.expectEqualStrings(want, have);
    }
};

test "empty text is one empty line; a line break alone, two" {
    const f = try Fixture.init();
    defer f.deinit();
    try equal(Laid{ .glyphs = &.{}, .width = 0, .height = 18, .lines = 1, .truncated = false }, try f.lay("", .{}));
    const breaks = try f.lay("\n", .{});
    try equal(@as(u16, 2), breaks.lines);
    try equal(@as(i32, 36), breaks.height);
}

test "glyphs at the quarter pixel, with bounds rounded out and 2 px above and below for the hinting" {
    const f = try Fixture.init();
    defer f.deinit();
    const laid = try f.lay("A A", .{ .max_width = 100 });
    try equal(@as(i32, 25), laid.width); // 510 + 530 + 510 = 1550 → 24.2
    try std.testing.expectEqualSlices(Placed, &.{
        .{ .glyph = 1, .x = 0, .y = 13, .subpixel = 0, .bounds = .{ .x = 0, .y = 0, .w = 7, .h = 15 } },
        // pen 1040: 16.25 px.
        .{ .glyph = 1, .x = 16, .y = 13, .subpixel = 1, .bounds = .{ .x = 16, .y = 0, .w = 7, .h = 15 } },
    }, laid.glyphs);
    try std.testing.expect(!laid.truncated);
}

test "lines break after spaces, at line breaks, and inside a word too long" {
    const f = try Fixture.init();
    defer f.deinit();
    const narrow: Options = .{ .max_width = 20 };
    try f.expectLines(&.{ "AA", "AA" }, "AA AA", narrow);
    try f.expectLines(&.{ "AA", "AA" }, "AA\tAA", narrow);
    try f.expectLines(&.{ "AA", "AA" }, "AAAA", narrow);
    try f.expectLines(&.{ "A", "A" }, "A    A", .{ .max_width = 10 });
    try f.expectLines(&.{ "A", "A", "A", "" }, "A\nA\r\nA\r", .{});
    try f.expectLines(&.{"AAAA"}, "AAAA", .{});
    // A no-break space is no place to break.
    try f.expectLines(&.{ "A", "A" }, "A A", .{ .max_width = 10 });
    try f.expectLines(&.{ "A", "", "A" }, "A\u{A0}A", .{ .max_width = 10 });
}

test "spaces at the end of a line do not count; after a line break, at its start, they do" {
    const f = try Fixture.init();
    defer f.deinit();
    try equal(@as(i32, 8), (try f.lay("A   ", .{})).width);
    const indented = try f.lay("A\n  A", .{});
    try equal(@as(i32, 25), indented.width); // 530 + 530 + 510 = 1570 → 24.5
    try equal(@as(i32, 16), indented.glyphs[1].x);
}

test "an ellipsis cuts a line too wide, after the last glyph it fits behind" {
    const f = try Fixture.init();
    defer f.deinit();
    const laid = try f.lay("A AAAAA", .{ .max_width = 40, .wrap = false });
    try std.testing.expect(laid.truncated);
    try equal(@as(i32, 33), laid.width); // 510 + 1560 = 2070 → 32.3
    const xs = [_][2]i32{ .{ 0, 0 }, .{ 8, 0 }, .{ 16, 0 }, .{ 24, 1 } };
    try equal(xs.len, laid.glyphs.len);
    for (xs, laid.glyphs) |x, placed| {
        try equal(x[0], placed.x);
        try equal(x[1], @as(i32, placed.subpixel));
    }
    try f.expectLines(&.{"..."}, "AAAA", .{ .max_width = 30, .wrap = false });
    try f.expectLines(&.{"AAAA"}, "AAAA", .{ .max_width = 40, .wrap = false });
}

test "nothing fits: one line, empty or only the ellipsis" {
    const f = try Fixture.init();
    defer f.deinit();
    for ([_]Options{ .{ .max_width = 0 }, .{ .max_width = -5, .max_lines = 3 }, .{ .max_width = 5 } }) |options| {
        const laid = try f.lay("A", options);
        try equal(@as(u16, 1), laid.lines);
        try equal(@as(usize, 0), laid.glyphs.len);
        try std.testing.expect(laid.truncated);
    }
    try f.expectLines(&.{""}, "AA AA", .{ .max_width = 0 });
}

test "with lines left out, the last kept ends in an ellipsis, or is only cut without one" {
    const f = try Fixture.init();
    defer f.deinit();
    try f.expectLines(&.{ "A", "A..." }, "A\nA\nA", .{ .max_lines = 2 });
    const plain = try f.lay("A\nA\nA", .{ .max_lines = 2, .ellipsis = false });
    try equal(@as(usize, 2), plain.glyphs.len);
    try std.testing.expect(plain.truncated);
    const wide = try f.lay("AAAA", .{ .max_width = 20, .wrap = false, .ellipsis = false });
    try equal(@as(usize, 4), wide.glyphs.len);
    try std.testing.expect(wide.truncated);
    try f.expectLines(&.{ "A", "A" }, "A\nA", .{ .max_lines = 2 });
}

test "alignment to the width, or to the widest line" {
    const f = try Fixture.init();
    defer f.deinit();
    const cases = [_]struct { Options, i32 }{
        .{ .{ .max_width = 20 }, 0 },
        .{ .{ .max_width = 20, .alignment = .center }, 6 },
        .{ .{ .max_width = 21, .alignment = .center }, 6 },
        .{ .{ .max_width = 20, .alignment = .right }, 12 },
    };
    for (cases) |case| try equal(case[1], (try f.lay("A", case[0])).glyphs[0].x);
    const center = try f.lay("AA\nA", .{ .alignment = .center });
    try equal(@as(i32, 16), center.width);
    try equal(@as(i32, 4), center.glyphs[2].x);
    try equal(@as(i32, 8), (try f.lay("AA\nA", .{ .alignment = .right })).glyphs[2].x);
}

test "the width of a line is what measure gives" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const font: fonts.Font = try .parse(embedded.regular);
    const texts = [_][]const u8{
        "",            "A",                "AV",           "Ação",           "R$ 1.234,56", "Saldo do mês",
        "Wj ffi Ty", "Transferência PIX", "Café\u{A0}12", "a\u{303}",      "x\xFFy",      "1.000.000,00",
    };
    for (texts) |text| {
        const laid = try layouts.layout(arena.allocator(), &font, liberation_style, text, .{});
        try equal(try measures.measure(&font, liberation_style, text), laid.width);
    }
}

test "Liberation Sans: accents are one glyph each, kerning stays within a line, and its ellipsis is one glyph" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const font: fonts.Font = try .parse(embedded.regular);
    const acao = try layouts.layout(a, &font, liberation_style, "Ação", .{});
    try equal(@as(usize, 4), acao.glyphs.len);
    try equal(@as(u16, 169), acao.glyphs[1].glyph);
    try equal(@as(u16, 165), acao.glyphs[2].glyph);
    // 1366 − 152 = 1214: 18.97 px.
    const kerned = try layouts.layout(a, &font, liberation_style, "AV", .{});
    try equal(@as(i32, 19), kerned.glyphs[1].x);
    try equal(@as(i32, 0), (try layouts.layout(a, &font, liberation_style, "A\nV", .{})).glyphs[1].x);
    const cut = try layouts.layout(a, &font, liberation_style, "Saldo do mês de dezembro", .{ .max_width = 120, .wrap = false });
    try equal(@as(u16, 2031), cut.glyphs[cut.glyphs.len - 1].glyph);
    try std.testing.expect(cut.width <= 120);
    const nfd = try layouts.layout(a, &font, liberation_style, "a\u{303}", .{});
    try equal(font.glyphIndex(0x303), nfd.glyphs[1].glyph);
}

test "long text: no recursion, every line within the width" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const font: fonts.Font = try .parse(embedded.regular);
    var text: std.ArrayList(u8) = .empty;
    for (0..1000) |_| try text.appendSlice(a, "Mercado 12,34 ");
    const small: measures.Style = .{ .font = @enumFromInt(0), .size = 14 * 64, .scale = 120 };
    const laid = try layouts.layout(a, &font, small, text.items, .{ .max_width = 300 });
    try std.testing.expect(laid.lines > 30);
    try std.testing.expect(laid.width <= 300);
    try std.testing.expect(!laid.truncated);
}

test "out of memory is an error, never a crash" {
    const font: fonts.Font = try .parse(embedded.regular);
    try std.testing.checkAllAllocationFailures(std.testing.allocator, struct {
        fn run(gpa: std.mem.Allocator, f: *const fonts.Font) !void {
            var arena: std.heap.ArenaAllocator = .init(gpa);
            defer arena.deinit();
            const laid = try layouts.layout(arena.allocator(), f, liberation_style, "Ação\nR$ 1.234,56 no mês", .{ .max_width = 90, .max_lines = 2 });

            const commands = @import("infrastructure/ui/gfx/commands.zig");
            var list: commands.List = .empty;
            try layouts.emit(&list, arena.allocator(), laid, liberation_style, .{ 0, 0 }, .{ .r = 0, .g = 0, .b = 0, .a = 255 });
        }
    }.run, .{&font});
}
