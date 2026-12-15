const std = @import("std");
const commands = @import("gfx/commands.zig");
const cpu = @import("gfx/cpu/render.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const cache = @import("gfx/glyphs.zig");
const decoration = @import("platform/decoration.zig");
const fake = @import("support/fake.zig");
const reference = @import("support/reference.zig");

const testing = std.testing;
const size = [2]i32{ 320, 120 };

fn expectHit(expected: decoration.Part, point: [2]i32, maximized: bool) !void {
    try testing.expect(expected.eql(decoration.hit(size, point, maximized)));
}

test "the parts of the frame under the pointer" {
    try expectHit(.title, .{ 100, 20 }, false);
    try expectHit(.close, .{ 300, 20 }, false);
    try expectHit(.content, .{ 100, 80 }, false);
    try expectHit(.{ .edge = .top }, .{ 100, 2 }, false);
    try expectHit(.{ .edge = .bottom }, .{ 100, 118 }, false);
    try expectHit(.{ .edge = .left }, .{ 1, 60 }, false);
    try expectHit(.{ .edge = .right }, .{ 317, 60 }, false);
    try expectHit(.{ .edge = .top_left }, .{ 10, 3 }, false);
    try expectHit(.{ .edge = .top_right }, .{ 319, 10 }, false);
    try expectHit(.{ .edge = .bottom_left }, .{ 2, 110 }, false);
    try expectHit(.{ .edge = .bottom_right }, .{ 310, 119 }, false);
    try expectHit(.title, .{ 100, 2 }, true);
    try expectHit(.close, .{ 319, 0 }, true);
    try expectHit(.content, .{ 1, 60 }, true);
}

fn frame(comptime name: []const u8, surface: anytype, look: decoration.Look) !void {
    var arena: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena.deinit();
    const faces = [_]fonts.Font{try .parse(embedded.bold)};
    var glyphs: cache.Glyphs = try .init(testing.allocator, &faces, 256, 256);
    defer glyphs.deinit();
    glyphs.beginFrame();
    var list: commands.List = .empty;
    try decoration.draw(&list, arena.allocator(), .{ .font = &faces[0], .id = @enumFromInt(0) }, size, look);
    var images: fake.Images = .{};
    const black: commands.Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
    cpu.render(surface, try list.finish(), &.{surface.rect()}, .{ .glyphs = glyphs.source(), .images = images.source(), .background = black });
    try reference.check(name, surface);
}

test "the frame: a bar with the title centered and a close button, red under the pointer, at scale 1 and 2" {
    var small: fake.Canvas(320, 120, 320) = .{};
    try frame("decoration_1", small.surface(), .{ .title = "Extrato — Conta corrente" });
    var large: fake.Canvas(640, 240, 640) = .{};
    try frame("decoration_2_close", large.surface(), .{ .title = "Um título longo demais para caber na barra da janela", .hover = .close, .scale = 2 });
}
