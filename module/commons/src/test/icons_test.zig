const std = @import("std");
const testing = std.testing;

const icons = @import("icons.zig");

test "has every icon of Font Awesome Free 7.3.1" {
    try testing.expectEqualStrings("7.3.1", icons.version);
    try testing.expectEqual(1422, icons.count(.solid));
    try testing.expectEqual(169, icons.count(.regular));
    try testing.expectEqual(572, icons.count(.brands));
}

test "finds an icon by name, in its style" {
    const sun = icons.find(.solid, "sun") orelse return error.TestUnexpectedResult;
    try testing.expectEqualStrings("sun", sun.name);
    try testing.expect(std.mem.startsWith(u8, sun.path, "M320 32C328.4 32 336.3 36.4"));
    try testing.expect(icons.find(.regular, "sun") != null);
    try testing.expect(icons.find(.brands, "github") != null);
    try testing.expectEqual(null, icons.find(.brands, "sun"));
    try testing.expectEqual(null, icons.find(.solid, "no-such-icon"));
}

test "finds an icon by an alias" {
    const home = icons.find(.solid, "home") orelse return error.TestUnexpectedResult;
    try testing.expectEqualStrings("house", home.name);
    try testing.expectEqual(null, icons.find(.brands, "home"));
}

test "finds the first and the last icon of each style, and every one in order" {
    for ([_]icons.Style{ .solid, .regular, .brands }) |style| {
        var iterator = icons.iterator(style);
        var previous: []const u8 = "";
        var seen: usize = 0;
        while (iterator.next()) |icon| : (seen += 1) {
            try testing.expect(std.mem.order(u8, previous, icon.name) == .lt);
            const found = icons.find(style, icon.name) orelse return error.TestUnexpectedResult;
            try testing.expectEqualStrings(icon.path, found.path);
            previous = icon.name;
        }
        try testing.expectEqual(icons.count(style), seen);
    }
}

test "a table without a final new line nor a path" {
    const Table = @import("icons/catalog/types.zig").Table;
    const table: Table = .{ .text = "a M0 0z\nb" };
    try testing.expectEqualStrings("", (table.find("b") orelse return error.TestUnexpectedResult).path);
    try testing.expectEqual(null, table.find("c"));
    try testing.expectEqual(null, table.find("0"));
    var iterator = table.iterator();
    try testing.expectEqualStrings("a", (iterator.next() orelse return error.TestUnexpectedResult).name);
    try testing.expectEqualStrings("b", (iterator.next() orelse return error.TestUnexpectedResult).name);
    try testing.expectEqual(null, iterator.next());
    try testing.expectEqual(null, (Table{ .text = "" }).find("a"));
}

test "outlines every icon" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    for ([_]icons.Style{ .solid, .regular, .brands }) |style| {
        var iterator = icons.iterator(style);
        while (iterator.next()) |icon| {
            try icons.outline(testing.allocator, icon.path, &outline);
            try testing.expect(outline.contour_ends.items.len > 0);
            const last = outline.contour_ends.items[outline.contour_ends.items.len - 1];
            try testing.expectEqual(outline.points.items.len - 1, last);
            for (outline.points.items) |point| {
                try testing.expect(point.x > -100 and point.x < 800 and point.y > -200 and point.y < 740);
            }
        }
    }
}

test "lines keep their points, y up" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    try icons.outline(testing.allocator, "M0 0L640,640 L-10-20z M1 2 L3 4", &outline);
    try expectPoints(&.{ .{ 0, 640, 1 }, .{ 640, 0, 1 }, .{ -10, 660, 1 }, .{ 1, 638, 1 }, .{ 3, 636, 1 } }, outline);
    try testing.expectEqualSlices(u32, &.{ 2, 4 }, outline.contour_ends.items);
}

test "a cubic that is a quadratic becomes that one quadratic" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    // The quadratic (0, 640), (300, 340), (600, 640), y down: its controls raised to a cubic.
    try icons.outline(testing.allocator, "M0 0C200 200 400 200 600 0z", &outline);
    try expectPoints(&.{ .{ 0, 640, 1 }, .{ 300, 340, 0 }, .{ 600, 640, 1 } }, outline);
}

test "a cubic is cut into quadratics close to it" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    try icons.outline(testing.allocator, "M0 0C0 640 640 640 640 0", &outline);
    const points = outline.points.items;
    try testing.expect(points.len > 3);
    try testing.expectEqual(1, points.len % 2);
    try testing.expect(points[points.len - 1].x == 640 and points[points.len - 1].y == 640);
    for (1..points.len / 2 + 1) |piece| {
        const p0 = points[piece * 2 - 2];
        const control = points[piece * 2 - 1];
        const p3 = points[piece * 2];
        try testing.expect(p0.on and !control.on and p3.on);
        const x = 0.25 * p0.x + 0.5 * control.x + 0.25 * p3.x;
        const y = 0.25 * p0.y + 0.5 * control.y + 0.25 * p3.y;
        try testing.expect(distanceToCubic(x, y) <= @import("icons/outline/types.zig").tolerance);
    }
}

test "a huge cubic is cut into at most max_pieces" {
    const max_pieces = @import("icons/outline/types.zig").max_pieces;
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    try icons.outline(testing.allocator, "M0 0C0 9000000000 9 9 9 0", &outline);
    try testing.expectEqual(1 + 2 * max_pieces, outline.points.items.len);
}

test "refuses what is not the path data of an icon" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    for ([_][]const u8{ "L0 0", "C0 0 1 1 2 2", "M0 0z L1 1", "M0", "M- 1", "M0 0 1 1", "m0 0", "M0 0Q1 1 2 2" }) |path| {
        try testing.expectError(error.InvalidPath, icons.outline(testing.allocator, path, &outline));
    }
}

test "an empty path has no contour" {
    var outline: icons.Outline = .{};
    defer outline.deinit(testing.allocator);
    try icons.outline(testing.allocator, " ", &outline);
    try testing.expectEqual(0, outline.points.items.len);
    try testing.expectEqual(0, outline.contour_ends.items.len);
}

test "fails without memory" {
    const sun = icons.find(.solid, "sun") orelse return error.TestUnexpectedResult;
    try testing.checkAllAllocationFailures(testing.allocator, outlineOf, .{sun.path});
}

fn outlineOf(gpa: std.mem.Allocator, path: []const u8) !void {
    var outline: icons.Outline = .{};
    defer outline.deinit(gpa);
    try icons.outline(gpa, path, &outline);
}

fn expectPoints(expected: []const [3]f32, outline: icons.Outline) !void {
    try testing.expectEqual(expected.len, outline.points.items.len);
    for (expected, outline.points.items) |want, point| {
        try testing.expectApproxEqAbs(want[0], point.x, 0.001);
        try testing.expectApproxEqAbs(want[1], point.y, 0.001);
        try testing.expectEqual(want[2] == 1, point.on);
    }
}

/// The distance of (x, y), y up, to the cubic of the test, sampled finely.
fn distanceToCubic(x: f32, y: f32) f32 {
    var best: f32 = std.math.inf(f32);
    for (0..20001) |index| {
        const t = @as(f32, @floatFromInt(index)) / 20000;
        const u = 1 - t;
        const cx = 3 * u * t * t * 640 + t * t * t * 640;
        const cy = 640 - (3 * u * u * t * 640 + 3 * u * t * t * 640);
        best = @min(best, std.math.hypot(cx - x, cy - y));
    }
    return best;
}
