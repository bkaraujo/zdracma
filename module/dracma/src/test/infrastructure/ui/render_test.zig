const std = @import("std");
const equal = std.testing.expectEqual;

const gfx = @import("infrastructure/ui/gfx/commands.zig");
const Color = gfx.Color;
const Rect = gfx.Rect;
const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");
const fake = @import("support/fake.zig");
const reference = @import("support/reference.zig");

const white: Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };
const ink: Color = .{ .r = 20, .g = 40, .b = 120, .a = 255 };
const orange: Color = .{ .r = 240, .g = 120, .b = 20, .a = 200 };
const green: Color = .{ .r = 30, .g = 160, .b = 60, .a = 255 };

fn rect(x: i32, y: i32, w: i32, h: i32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}

fn px(value: f32) gfx.Fixed {
    return @intFromFloat(value * 64);
}

fn line(x0: f32, y0: f32, x1: f32, y1: f32, width: f32, color: Color) gfx.Line {
    return .{ .from = .{ .x = px(x0), .y = px(y0) }, .to = .{ .x = px(x1), .y = px(y1) }, .width = px(width), .color = color };
}

fn key(glyph: u16) gfx.GlyphKey {
    return .{ .font = @enumFromInt(0), .glyph = glyph, .size = 16 * 64, .scale = 120, .subpixel = 0 };
}

/// The commands of a test, in its own arena.
const Scene = struct {
    arena: std.heap.ArenaAllocator,
    list: gfx.List = .empty,

    fn init() Scene {
        return .{ .arena = .init(std.testing.allocator) };
    }

    fn deinit(self: *Scene) void {
        self.arena.deinit();
    }

    fn scratch(self: *Scene) std.mem.Allocator {
        return self.arena.allocator();
    }
};

const Backend = struct {
    glyphs: fake.Glyphs = .{},
    images: fake.Images = .{},

    fn sources(self: *Backend) cpu.Sources {
        return .{ .glyphs = self.glyphs.source(), .images = self.images.source(), .background = white };
    }
};

fn draw(surface: anytype, list: []const gfx.Command, dirty: []const Rect) void {
    var backend: Backend = .{};
    cpu.render(surface, list, dirty, backend.sources());
}

fn drawWhole(surface: @import("infrastructure/ui/gfx/cpu/surface.zig").Surface, list: []const gfx.Command) void {
    draw(surface, list, &.{surface.rect()});
}

fn rectangles(scene: *Scene) !void {
    const s = scene.scratch();
    try scene.list.fill(s, .{ .rect = rect(2, 2, 20, 12), .color = ink });
    try scene.list.fill(s, .{ .rect = rect(26, 2, 20, 12), .radius = 4, .color = ink });
    try scene.list.fill(s, .{ .rect = rect(50, 2, 12, 20), .radius = 100, .color = ink });
    try scene.list.fill(s, .{ .rect = rect(2, 26, 40, 30), .radius = 6, .color = orange });
    try scene.list.fill(s, .{ .rect = rect(20, 40, 40, 20), .color = orange });
}

test "rectangles with radius 0, 4 and the most" {
    var scene: Scene = .init();
    defer scene.deinit();
    try rectangles(&scene);
    var canvas: fake.Canvas(64, 64, 64) = .{};
    drawWhole(canvas.surface(), try scene.list.finish());
    try reference.check("fill", canvas.surface());
}

fn borders(scene: *Scene) !void {
    const s = scene.scratch();
    try scene.list.border(s, .{ .rect = rect(2, 2, 28, 20), .width = 1, .color = ink });
    try scene.list.border(s, .{ .rect = rect(34, 2, 28, 20), .radius = 6, .width = 1, .color = ink });
    try scene.list.border(s, .{ .rect = rect(2, 26, 28, 30), .radius = 4, .width = 5, .color = orange });
    try scene.list.border(s, .{ .rect = rect(34, 26, 28, 30), .radius = 12, .width = 3, .color = green });
}

test "thin and thick borders" {
    var scene: Scene = .init();
    defer scene.deinit();
    try borders(&scene);
    var canvas: fake.Canvas(64, 64, 64) = .{};
    drawWhole(canvas.surface(), try scene.list.finish());
    try reference.check("border", canvas.surface());
}

fn lines(scene: *Scene) !void {
    const s = scene.scratch();
    try scene.list.line(s, line(4, 4.5, 60, 4.5, 1, ink));
    try scene.list.line(s, line(4.5, 8, 4.5, 60, 1, ink));
    try scene.list.line(s, line(10, 10, 58, 58, 2, ink));
    try scene.list.line(s, line(10, 20, 60, 24, 1.5, orange));
    try scene.list.line(s, line(10, 40, 40, 60, 0.4, green));
    try scene.list.line(s, line(50, 12, 50, 12.25, 3, green));
}

test "lines: horizontal, vertical, 45 degrees, almost flat and hairline" {
    var scene: Scene = .init();
    defer scene.deinit();
    try lines(&scene);
    var canvas: fake.Canvas(64, 64, 64) = .{};
    drawWhole(canvas.surface(), try scene.list.finish());
    try reference.check("line", canvas.surface());
}

fn glyphsAndImages(scene: *Scene) !void {
    const s = scene.scratch();
    for (1..8) |n| {
        const x: i32 = @intCast(2 + n * 8);
        try scene.list.glyph(s, .{ .key = key(@intCast(n)), .origin = .{ x, 14 }, .bounds = rect(x, 4, 8, 10), .color = ink });
    }
    try scene.list.glyph(s, .{ .key = key(0), .origin = .{ 2, 30 }, .bounds = rect(2, 20, 8, 10), .color = ink });
    try scene.list.glyph(s, .{ .key = key(3), .origin = .{ 12, 30 }, .bounds = rect(12, 20, 8, 10), .color = orange });
    try scene.list.fill(s, .{ .rect = rect(0, 34, 64, 30), .color = green });
    try scene.list.image(s, .{ .id = @enumFromInt(1), .dest = rect(2, 36, 4, 4) });
    try scene.list.image(s, .{ .id = @enumFromInt(1), .dest = rect(10, 36, 24, 24) });
    try scene.list.image(s, .{ .id = @enumFromInt(1), .dest = rect(40, 36, 3, 2) });
    try scene.list.image(s, .{ .id = @enumFromInt(2), .dest = rect(40, 44, 8, 8) });
    try scene.list.image(s, .{ .id = @enumFromInt(9), .dest = rect(50, 44, 8, 8) });
}

test "glyphs in colors and images with alpha" {
    var scene: Scene = .init();
    defer scene.deinit();
    try glyphsAndImages(&scene);
    var canvas: fake.Canvas(64, 64, 64) = .{};
    drawWhole(canvas.surface(), try scene.list.finish());
    try reference.check("glyph_image", canvas.surface());
}

/// Every kind of command, some under nested clips.
fn mixed(scene: *Scene) !void {
    const s = scene.scratch();
    try scene.list.pushClip(s, rect(8, 8, 48, 48));
    try rectangles(scene);
    try scene.list.pushClip(s, rect(30, 0, 64, 40));
    try borders(scene);
    try lines(scene);
    try scene.list.popClip(s);
    try scene.list.pushClip(s, rect(0, 0, 0, 0));
    try glyphsAndImages(scene);
    try scene.list.popClip(s);
    try scene.list.popClip(s);
    try glyphsAndImages(scene);
}

test "nested clips cut each kind of command" {
    var scene: Scene = .init();
    defer scene.deinit();
    try mixed(&scene);
    var canvas: fake.Canvas(64, 64, 64) = .{};
    drawWhole(canvas.surface(), try scene.list.finish());
    try reference.check("clip", canvas.surface());
}

test "a grid of dirty rectangles draws the same as the whole frame" {
    var scene: Scene = .init();
    defer scene.deinit();
    try mixed(&scene);
    const list = try scene.list.finish();
    var whole: fake.Canvas(64, 64, 64) = .{};
    drawWhole(whole.surface(), list);
    var grid: [16]Rect = undefined;
    for (&grid, 0..) |*cell, index| {
        const n: i32 = @intCast(index);
        cell.* = rect(@mod(n, 4) * 16, @divFloor(n, 4) * 16, 16, 16);
    }
    var parts: fake.Canvas(64, 64, 64) = .{};
    draw(parts.surface(), list, &grid);
    try equal(reference.hash(&whole.pixels), reference.hash(&parts.pixels));
}

test "nothing is written outside the dirty rectangle, the surface and the stride" {
    var scene: Scene = .init();
    defer scene.deinit();
    try mixed(&scene);
    var canvas: fake.Canvas(48, 40, 56) = .{};
    const dirty = rect(-10, 6, 40, 100);
    draw(canvas.surface(), try scene.list.finish(), &.{dirty});
    for (canvas.pixels, 0..) |pixel, index| {
        const x: i32 = @intCast(index % 56);
        const y: i32 = @intCast(index / 56);
        const inside = x < 30 and y >= 6 and x < 48;
        if (!inside) try equal(fake.pattern, pixel);
    }
}

test "the glyph source is not asked for a glyph out of the dirty rectangle" {
    var scene: Scene = .init();
    defer scene.deinit();
    try scene.list.glyph(scene.scratch(), .{ .key = key(1), .origin = .{ 40, 50 }, .bounds = rect(40, 40, 8, 10), .color = ink });
    var backend: Backend = .{};
    var canvas: fake.Canvas(64, 64, 64) = .{};
    cpu.render(canvas.surface(), try scene.list.finish(), &.{rect(0, 0, 10, 10)}, backend.sources());
    try equal(@as(u32, 0), backend.glyphs.asked);
}

test "what an opaque rectangle hides whole is not drawn; what shows beside it, or comes after it, is" {
    const Case = struct { cover: gfx.Fill, asked: u32 };
    const whole = rect(16, 0, 48, 64);
    for ([_]Case{
        .{ .cover = .{ .rect = whole, .color = ink }, .asked = 2 },
        .{ .cover = .{ .rect = whole, .color = orange }, .asked = 3 },
        .{ .cover = .{ .rect = whole, .radius = 4, .color = ink }, .asked = 3 },
        .{ .cover = .{ .rect = rect(30, 30, 12, 12), .color = ink }, .asked = 3 },
    }) |case| {
        var scene: Scene = .init();
        defer scene.deinit();
        const s = scene.scratch();
        // One beside the rectangle in part, one under it, one over it.
        try scene.list.glyph(s, .{ .key = key(1), .origin = .{ 12, 40 }, .bounds = rect(12, 30, 8, 10), .color = green });
        try scene.list.glyph(s, .{ .key = key(2), .origin = .{ 32, 40 }, .bounds = rect(32, 30, 8, 10), .color = green });
        try scene.list.fill(s, case.cover);
        try scene.list.glyph(s, .{ .key = key(3), .origin = .{ 50, 40 }, .bounds = rect(50, 30, 8, 10), .color = green });
        var backend: Backend = .{};
        var canvas: fake.Canvas(64, 64, 64) = .{};
        cpu.render(canvas.surface(), try scene.list.finish(), &.{rect(0, 0, 64, 64)}, backend.sources());
        try equal(case.asked, backend.glyphs.asked);
    }
}

test "a clip deeper than the list allows is cut at the deepest" {
    var commands: [gfx.max_depth + 3]gfx.Command = undefined;
    for (commands[0 .. gfx.max_depth + 1]) |*command| command.* = .{ .push_clip = rect(0, 0, 8, 8) };
    commands[gfx.max_depth + 1] = .pop_clip;
    commands[gfx.max_depth + 2] = .{ .fill = .{ .rect = rect(0, 0, 16, 16), .color = ink } };
    var canvas: fake.Canvas(16, 16, 16) = .{};
    drawWhole(canvas.surface(), &commands);
    try equal(@as(u32, 0xFF142878), canvas.pixels[0]);
    try equal(@as(u32, 0xFFFFFFFF), canvas.pixels[15]);
}
