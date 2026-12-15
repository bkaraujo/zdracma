const std = @import("std");
const commands = @import("gfx/commands.zig");
const sources = @import("gfx/sources.zig");
const cpu = @import("gfx/cpu/render.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const cache = @import("gfx/glyphs.zig");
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

test "the same text through the glyph cache draws the same" {
    const list = [_]fonts.Font{try .parse(embedded.regular)};
    var glyphs: cache.Glyphs = try .init(std.testing.allocator, &list, 128, 128);
    defer glyphs.deinit();
    glyphs.beginFrame();
    var small: fake.Canvas(136, 24, 136) = .{};
    try text("text_acao_16", small.surface(), &list[0], glyphs.source(), 16);
    var large: fake.Canvas(272, 44, 272) = .{};
    try text("text_acao_32", large.surface(), &list[0], glyphs.source(), 32);
}
