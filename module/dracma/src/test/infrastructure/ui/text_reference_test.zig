const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");
const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const cache = @import("infrastructure/ui/gfx/glyphs.zig");
const sources = @import("infrastructure/ui/gfx/sources.zig");
const direct = @import("support/direct.zig");
const fake = @import("support/fake.zig");
const reference = @import("support/reference.zig");

const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

/// "Ação R$ 1.234,56" in black on white, at `pixels` px, drawn by the CPU backend with the glyphs of `glyphs`.
fn text(comptime name: []const u8, surface: anytype, font: *const fonts.Font, glyphs: sources.GlyphSource, pixels: u16) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var list: commands.List = .empty;
    const where: direct.Line = .{ .font = font, .glyphs = glyphs, .at = .{ 4, pixels + 2 }, .size = pixels * 64 };
    try direct.line(arena.allocator(), &list, "Ação R$ 1.234,56", where);
    var images: fake.Images = .{};
    cpu.render(surface, try list.finish(), &.{surface.rect()}, .{ .glyphs = glyphs, .images = images.source(), .background = white });
    try reference.check(name, surface);
}

test "Ação R$ 1.234,56 at 16 and 32 px, rasterized directly" {
    const font: fonts.Font = try .parse(embedded.regular);
    var glyphs: direct.Glyphs = .{ .font = &font };
    defer glyphs.deinit();
    var small: fake.Canvas(136, 24, 136) = .{};
    try text("text_acao_16", small.surface(), &font, glyphs.source(), 16);
    var large: fake.Canvas(272, 44, 272) = .{};
    try text("text_acao_32", large.surface(), &font, glyphs.source(), 32);
}

test "the same text through the glyph cache draws hinted: sharper stems, its own references" {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(std.testing.allocator, &list, 128, 128);
    defer glyphs.deinit();
    glyphs.beginFrame();
    var small: fake.Canvas(136, 24, 136) = .{};
    try text("text_acao_16_hinted", small.surface(), &list[0], glyphs.source(), 16);
    var large: fake.Canvas(272, 44, 272) = .{};
    try text("text_acao_32_hinted", large.surface(), &list[0], glyphs.source(), 32);
}

test "a block laid out in lines, centered, draws within the bounds of its glyphs" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(std.testing.allocator, &list, 256, 256);
    defer glyphs.deinit();
    glyphs.beginFrame();

    const layouts = @import("infrastructure/ui/gfx/text/layout.zig");
    const style: layouts.Style = .{ .font = @enumFromInt(0), .size = 15 * 64, .scale = 150 };
    const options: layouts.Options = .{ .max_width = 150, .max_lines = 4, .alignment = .center };
    const laid = try layouts.layout(a, &list[0], style, "Transferência PIX de R$ 1.234,56 para Maria José, recebida às 14h no mês de dezembro", options);
    var commands_list: commands.List = .empty;
    try layouts.emit(&commands_list, a, laid, style, .{ 5, 3 }, .{ .r = 20, .g = 40, .b = 90, .a = 255 });
    var canvas: fake.Canvas(160, 100, 160) = .{};
    const surface = canvas.surface();
    var images: fake.Images = .{};
    const drawn = try commands_list.finish();
    cpu.render(surface, drawn, &.{surface.rect()}, .{ .glyphs = glyphs.source(), .images = images.source(), .background = white });
    try reference.check("text_block_center", surface);
    const blank = canvas.pixels[0];
    for (0..100) |y| for (0..160) |x| {
        if (canvas.pixels[y * 160 + x] == blank) continue;
        const pixel: commands.Rect = .{ .x = @intCast(x), .y = @intCast(y), .w = 1, .h = 1 };
        const inside = for (drawn) |command| {
            if (commands.bounds(command).?.contains(pixel)) break true;
        } else false;
        try std.testing.expect(inside);
    };
}
