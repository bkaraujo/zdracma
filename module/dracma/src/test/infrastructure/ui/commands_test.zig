const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const gfx = @import("infrastructure/ui/gfx/commands.zig");
const Rect = gfx.Rect;

const black: gfx.Color = .{ .r = 0, .g = 0, .b = 0, .a = 255 };
const clear: gfx.Color = .{ .r = 0, .g = 0, .b = 0, .a = 0 };

fn rect(x: i32, y: i32, w: i32, h: i32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}

test "fixed point rounds to whole pixels" {
    try equal(@as(gfx.Fixed, 128), try gfx.fromPixels(2));
    try std.testing.expectError(error.Overflow, gfx.fromPixels(std.math.maxInt(i32)));
    try equal(@as(i32, 1), gfx.floor(127));
    try equal(@as(i32, 2), gfx.ceil(65));
    try equal(@as(i32, 1), gfx.ceil(64));
    try equal(@as(i32, -1), gfx.floor(-1));
    try equal(@as(i32, 0), gfx.ceil(-1));
}

test "rectangles intersect only when they overlap" {
    try equal(rect(5, 5, 5, 5), rect(0, 0, 10, 10).intersect(rect(5, 5, 10, 10)));
    try equal(rect(2, 2, 2, 2), rect(0, 0, 10, 10).intersect(rect(2, 2, 2, 2)));
    try expect(rect(0, 0, 10, 10).intersect(rect(10, 0, 5, 5)).isEmpty());
    try expect(rect(0, 0, 10, 10).intersect(rect(20, 20, 5, 5)).isEmpty());
    try expect(Rect.empty.intersect(rect(0, 0, 5, 5)).isEmpty());
    try expect(rect(0, 0, -1, 5).isEmpty());
}

test "the union leaves the empty one out" {
    try equal(rect(0, 0, 15, 20), rect(0, 0, 10, 10).unite(rect(5, 5, 10, 15)));
    try equal(rect(1, 1, 2, 2), Rect.empty.unite(rect(1, 1, 2, 2)));
    try equal(rect(1, 1, 2, 2), rect(1, 1, 2, 2).unite(Rect.empty));
}

test "contains, area and outset" {
    try expect(rect(0, 0, 10, 10).contains(rect(2, 2, 8, 8)));
    try expect(!rect(0, 0, 10, 10).contains(rect(2, 2, 9, 8)));
    try expect(rect(0, 0, 10, 10).contains(Rect.empty));
    try expect(!Rect.empty.contains(rect(0, 0, 1, 1)));
    try equal(@as(i64, 0), Rect.empty.area());
    try equal(@as(i64, 50), rect(0, 0, 5, 10).area());
    try equal(rect(-1, -1, 12, 12), rect(0, 0, 10, 10).outset(1));
    try equal(rect(4, 4, 2, 2), rect(0, 0, 10, 10).outset(-4));
    try expect(rect(0, 0, 10, 10).outset(-5).isEmpty());
}

test "the bounds of each command" {
    try equal(rect(1, 2, 3, 4), gfx.bounds(.{ .fill = .{ .rect = rect(1, 2, 3, 4), .color = black } }).?);
    try equal(rect(1, 2, 3, 4), gfx.bounds(.{ .border = .{ .rect = rect(1, 2, 3, 4), .width = 1, .color = black } }).?);
    try equal(rect(1, 2, 3, 4), gfx.bounds(.{ .image = .{ .id = @enumFromInt(1), .dest = rect(1, 2, 3, 4) } }).?);
    const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 3, .size = 16 * 64, .scale = 120, .subpixel = 0 };
    try equal(rect(5, 0, 8, 12), gfx.bounds(.{ .glyph = .{ .key = key, .origin = .{ 5, 10 }, .bounds = rect(5, 0, 8, 12), .color = black } }).?);
    try equal(@as(?Rect, null), gfx.bounds(.{ .push_clip = rect(0, 0, 1, 1) }));
    try equal(@as(?Rect, null), gfx.bounds(.pop_clip));
    // From (10, 10) to (20, 10), 2 px wide: a pixel of fringe past the half width.
    const flat: gfx.Line = .{ .from = .{ .x = 640, .y = 640 }, .to = .{ .x = 1280, .y = 640 }, .width = 128, .color = black };
    try equal(rect(8, 8, 14, 4), gfx.bounds(.{ .line = flat }).?);
    const diagonal: gfx.Line = .{ .from = .{ .x = 1280, .y = 1280 }, .to = .{ .x = 0, .y = 0 }, .width = 32, .color = black };
    try equal(rect(-2, -2, 24, 24), gfx.bounds(.{ .line = diagonal }).?);
}

test "a command that draws nothing is left out" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var list: gfx.List = .empty;
    try list.fill(scratch, .{ .rect = rect(0, 0, 0, 5), .color = black });
    try list.fill(scratch, .{ .rect = rect(0, 0, 5, 5), .color = clear });
    try list.border(scratch, .{ .rect = rect(0, 0, 5, -1), .width = 1, .color = black });
    try list.border(scratch, .{ .rect = rect(0, 0, 5, 5), .width = 1, .color = clear });
    try list.border(scratch, .{ .rect = rect(0, 0, 5, 5), .width = 0, .color = black });
    const point: gfx.Point = .{ .x = 64, .y = 64 };
    try list.line(scratch, .{ .from = point, .to = point, .width = 64, .color = black });
    try list.line(scratch, .{ .from = point, .to = .{ .x = 0, .y = 64 }, .width = 0, .color = black });
    try list.line(scratch, .{ .from = point, .to = .{ .x = 64, .y = 0 }, .width = 64, .color = clear });
    const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 3, .size = 64, .scale = 120, .subpixel = 1 };
    try list.glyph(scratch, .{ .key = key, .origin = .{ 0, 0 }, .bounds = Rect.empty, .color = black });
    try list.glyph(scratch, .{ .key = key, .origin = .{ 0, 0 }, .bounds = rect(0, 0, 1, 1), .color = clear });
    try list.image(scratch, .{ .id = @enumFromInt(0), .dest = Rect.empty });
    try equal(@as(usize, 0), (try list.finish()).len);
}

test "the radius and the border are limited to half the rectangle" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var list: gfx.List = .empty;
    try list.fill(scratch, .{ .rect = rect(0, 0, 10, 6), .radius = 40, .color = black });
    try list.border(scratch, .{ .rect = rect(0, 0, 10, 6), .radius = 2, .width = 1, .color = black });
    try list.border(scratch, .{ .rect = rect(0, 0, 10, 6), .radius = 9, .width = 3, .color = black });
    const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 3, .size = 64, .scale = 120, .subpixel = 1 };
    try list.glyph(scratch, .{ .key = key, .origin = .{ 0, 0 }, .bounds = rect(0, 0, 1, 1), .color = black });
    try list.image(scratch, .{ .id = @enumFromInt(0), .dest = rect(0, 0, 1, 1) });
    try list.line(scratch, .{ .from = .{ .x = 0, .y = 0 }, .to = .{ .x = 64, .y = 0 }, .width = 64, .color = black });
    const commands = try list.finish();
    try equal(@as(usize, 6), commands.len);
    try equal(@as(u16, 3), commands[0].fill.radius);
    try equal(@as(u16, 2), commands[1].border.radius);
    try equal(@as(u16, 3), commands[2].fill.radius);
}

test "the far edges must fit" {
    var list: gfx.List = .empty;
    const far = rect(std.math.maxInt(i32), 0, 1, 1);
    const scratch = std.testing.failing_allocator;
    try std.testing.expectError(error.Overflow, list.fill(scratch, .{ .rect = far, .color = black }));
    try std.testing.expectError(error.Overflow, list.border(scratch, .{ .rect = far, .width = 1, .color = black }));
    try std.testing.expectError(error.Overflow, list.image(scratch, .{ .id = @enumFromInt(0), .dest = far }));
    try std.testing.expectError(error.Overflow, list.pushClip(scratch, rect(0, std.math.maxInt(i32), 1, 1)));
    const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 0, .size = 64, .scale = 120, .subpixel = 0 };
    try std.testing.expectError(error.Overflow, list.glyph(scratch, .{ .key = key, .origin = .{ 0, 0 }, .bounds = far, .color = black }));
}

test "clips are balanced and at most 32 deep" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    var list: gfx.List = .empty;
    try std.testing.expectError(error.UnbalancedClip, list.popClip(scratch));
    try list.pushClip(scratch, Rect.empty);
    try std.testing.expectError(error.UnbalancedClip, list.finish());
    for (1..gfx.max_depth) |_| try list.pushClip(scratch, rect(0, 0, 4, 4));
    try std.testing.expectError(error.ClipTooDeep, list.pushClip(scratch, rect(0, 0, 4, 4)));
    for (0..gfx.max_depth) |_| try list.popClip(scratch);
    try equal(@as(usize, 2 * gfx.max_depth), (try list.finish()).len);
}

test "out of memory in each append" {
    var list: gfx.List = .empty;
    const failing = std.testing.failing_allocator;
    const no = error.OutOfMemory;
    try std.testing.expectError(no, list.fill(failing, .{ .rect = rect(0, 0, 1, 1), .color = black }));
    try std.testing.expectError(no, list.border(failing, .{ .rect = rect(0, 0, 9, 9), .width = 1, .color = black }));
    try std.testing.expectError(no, list.line(failing, .{ .from = .{ .x = 0, .y = 0 }, .to = .{ .x = 9, .y = 0 }, .width = 64, .color = black }));
    try std.testing.expectError(no, list.image(failing, .{ .id = @enumFromInt(0), .dest = rect(0, 0, 1, 1) }));
    try std.testing.expectError(no, list.pushClip(failing, rect(0, 0, 1, 1)));
    const key: gfx.GlyphKey = .{ .font = @enumFromInt(0), .glyph = 0, .size = 64, .scale = 120, .subpixel = 0 };
    try std.testing.expectError(no, list.glyph(failing, .{ .key = key, .origin = .{ 0, 0 }, .bounds = rect(0, 0, 1, 1), .color = black }));
    list.depth = 1;
    try std.testing.expectError(no, list.popClip(failing));
    try equal(@as(u8, 1), list.depth);
}
