const std = @import("std");
const commands = @import("gfx/commands.zig");
const cpu = @import("gfx/cpu/render.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const direct = @import("support/direct.zig");
const fake = @import("support/fake.zig");
const reference = @import("support/reference.zig");

const white: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

/// "Ação R$ 1.234,56" in black on white, at `pixels` px, drawn by the CPU backend with glyphs rasterized directly.
fn text(comptime name: []const u8, surface: anytype, pixels: u16) !void {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const font: fonts.Font = try .parse(embedded.regular);
    var glyphs: direct.Glyphs = .{ .font = &font };
    defer glyphs.deinit();
    var list: commands.List = .empty;
    try direct.line(arena.allocator(), &glyphs, &list, "Ação R$ 1.234,56", .{ 4, pixels + 2 }, pixels * 64);
    var images: fake.Images = .{};
    const sources: cpu.Sources = .{ .glyphs = glyphs.source(), .images = images.source(), .background = white };
    cpu.render(surface, try list.finish(), &.{surface.rect()}, sources);
    try reference.check(name, surface);
}

test "Ação R$ 1.234,56 at 16 px" {
    var canvas: fake.Canvas(136, 24, 136) = .{};
    try text("text_acao_16", canvas.surface(), 16);
}

test "Ação R$ 1.234,56 at 32 px" {
    var canvas: fake.Canvas(272, 44, 272) = .{};
    try text("text_acao_32", canvas.surface(), 32);
}
