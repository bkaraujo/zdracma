const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const atlases = @import("infrastructure/ui/gfx/atlas.zig");
const Atlas = atlases.Atlas;
const Entry = atlases.Entry;
const commands = @import("infrastructure/ui/gfx/commands.zig");

fn key(n: u16) commands.GlyphKey {
    return .{ .font = @enumFromInt(0), .glyph = n, .size = 16 * 64, .scale = 120, .subpixel = 0 };
}

/// Bitmaps whose pixels say which glyph and where: `n · 31 + index`.
const Bitmaps = struct {
    buffer: [64 * 64]u8 = undefined,

    fn of(self: *Bitmaps, n: u16, width: u16, height: u16) atlases.Bitmap {
        const pixels = self.buffer[0 .. @as(usize, width) * height];
        for (pixels, 0..) |*pixel, index| pixel.* = @truncate(n *% 31 +% index);
        return .{ .pixels = pixels, .width = width, .height = height, .left = -1, .top = -@as(i16, @intCast(height)) };
    }
};

fn put(atlas: *Atlas, bitmaps: *Bitmaps, n: u16, width: u16, height: u16) !Entry {
    return atlas.put(gpa, key(n), bitmaps.of(n, width, height));
}

fn expectContent(atlas: *const Atlas, bitmaps: *Bitmaps, n: u16, entry: Entry) !void {
    const bitmap = bitmaps.of(n, entry.width, entry.height);
    const coverage = atlas.coverage(entry);
    for (0..entry.height) |row| {
        const line = coverage.pixels[row * coverage.stride ..][0..entry.width];
        try std.testing.expectEqualSlices(u8, bitmap.pixels[row * entry.width ..][0..entry.width], line);
    }
}

fn apart(a: Entry, b: Entry) bool {
    return a.x + a.width <= b.x or b.x + b.width <= a.x or a.y + a.height <= b.y or b.y + b.height <= a.y;
}

test "glyphs of many sizes are packed inside the atlas, apart, each with its pixels" {
    var atlas: Atlas = try .init(gpa, 64, 64);
    defer atlas.deinit(gpa);
    var bitmaps: Bitmaps = .{};
    var entries: [24]Entry = undefined;
    for (&entries, 0..) |*entry, n| {
        entry.* = try put(&atlas, &bitmaps, @intCast(n), @intCast(3 + n % 9), @intCast(3 + n * 5 % 11));
        try std.testing.expect(entry.x + entry.width <= 64 and entry.y + entry.height <= 64);
    }
    for (entries, 0..) |a, i| {
        for (entries[i + 1 ..]) |b| try std.testing.expect(apart(a, b));
        try expectContent(&atlas, &bitmaps, @intCast(i), a);
        try equal(a, atlas.get(key(@intCast(i))).?);
    }
    try equal(entries[3], try put(&atlas, &bitmaps, 3, 9, 9));
}

test "a glyph goes to a shelf at most one step taller than it needs" {
    var atlas: Atlas = try .init(gpa, 64, 64);
    defer atlas.deinit(gpa);
    var bitmaps: Bitmaps = .{};
    try equal(@as(u16, 0), (try put(&atlas, &bitmaps, 0, 4, 18)).y);
    try equal(@as(u16, 20), (try put(&atlas, &bitmaps, 1, 4, 10)).y);
    try equal(@as(u16, 0), (try put(&atlas, &bitmaps, 2, 4, 14)).y);
    try equal(@as(u16, 20), (try put(&atlas, &bitmaps, 3, 4, 9)).y);
}

test "the least recently used glyphs leave first, and their spans merge" {
    var atlas: Atlas = try .init(gpa, 16, 8);
    defer atlas.deinit(gpa);
    var bitmaps: Bitmaps = .{};
    atlas.beginFrame();
    for (0..4) |n| _ = try put(&atlas, &bitmaps, @intCast(n), 3, 5);
    _ = try put(&atlas, &bitmaps, 9, 0, 5);
    atlas.beginFrame();
    _ = atlas.get(key(1));
    _ = atlas.get(key(3));
    atlas.beginFrame();
    const wide = try put(&atlas, &bitmaps, 4, 7, 5);
    try equal(@as(u16, 0), wide.x);
    try expectContent(&atlas, &bitmaps, 4, wide);
    for ([_]u16{ 0, 1, 2 }) |n| try equal(@as(?Entry, null), atlas.get(key(n)));
    try std.testing.expect(atlas.get(key(3)) != null);
    try std.testing.expect(atlas.get(key(9)) != null);
}

test "an empty shelf leaves the atlas, and its place takes a new one" {
    var atlas: Atlas = try .init(gpa, 8, 16);
    defer atlas.deinit(gpa);
    var bitmaps: Bitmaps = .{};
    atlas.beginFrame();
    try equal(@as(u16, 0), (try put(&atlas, &bitmaps, 0, 3, 7)).y);
    try equal(@as(u16, 8), (try put(&atlas, &bitmaps, 1, 5, 3)).y);
    atlas.beginFrame();
    _ = atlas.get(key(1));
    atlas.beginFrame();
    const full = try put(&atlas, &bitmaps, 2, 7, 7);
    try equal(Entry{ .x = 0, .y = 0, .width = 7, .height = 7, .left = -1, .top = -7 }, full);
    try std.testing.expect(atlas.get(key(1)) != null);
    try equal(@as(?Entry, null), atlas.get(key(0)));
}

test "what this frame uses stays; too large never fits" {
    var atlas: Atlas = try .init(gpa, 8, 8);
    defer atlas.deinit(gpa);
    var bitmaps: Bitmaps = .{};
    atlas.beginFrame();
    _ = try put(&atlas, &bitmaps, 0, 7, 7);
    try std.testing.expectError(error.AtlasFull, put(&atlas, &bitmaps, 1, 3, 3));
    atlas.beginFrame();
    _ = try put(&atlas, &bitmaps, 1, 3, 3);
    try equal(@as(?Entry, null), atlas.get(key(0)));
    try std.testing.expectError(error.GlyphTooLarge, put(&atlas, &bitmaps, 2, 8, 2));
    try std.testing.expectError(error.GlyphTooLarge, put(&atlas, &bitmaps, 2, 2, 8));
    const empty = try put(&atlas, &bitmaps, 3, 0, 0);
    try equal(@as(usize, 0), atlas.coverage(empty).pixels.len);
}

fn churn(allocator: std.mem.Allocator) !void {
    var atlas: Atlas = try .init(allocator, 16, 16);
    defer atlas.deinit(allocator);
    var bitmaps: Bitmaps = .{};
    for (0..12) |n| {
        atlas.beginFrame();
        _ = try atlas.put(allocator, key(@intCast(n)), bitmaps.of(@intCast(n), @intCast(2 + n % 5), @intCast(2 + n % 7)));
    }
}

test "out of memory in the map, the shelves and the free spans" {
    try std.testing.checkAllAllocationFailures(gpa, churn, .{});
}
