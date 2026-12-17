const std = @import("std");
const gpa = std.testing.allocator;

/// A glyph of Liberation Sans hinted at `ppem`, its points in 26.6 as FreeType 2.13 (interpreter 40) gives them.
const Case = struct { glyph: u16, ppem: i32, points: []const [2]i32 };

const cases = [_]Case{
    .{ .glyph = 36, .ppem = 12, .points = &.{
        .{ 438, 0 },   .{ 377, 200 }, .{ 137, 200 }, .{ 76, 0 },    .{ 2, 0 },     .{ 217, 576 },
        .{ 299, 576 }, .{ 511, 0 },   .{ 257, 522 }, .{ 254, 511 }, .{ 244, 480 }, .{ 226, 431 },
        .{ 158, 256 }, .{ 356, 256 }, .{ 288, 432 }, .{ 278, 458 }, .{ 267, 491 },
    } },
    .{ .glyph = 68, .ppem = 13, .points = &.{
        .{ 168, 0 },   .{ 102, 0 },   .{ 35, 65 },   .{ 35, 121 },  .{ 35, 184 },  .{ 125, 252 }, .{ 225, 254 },
        .{ 324, 256 }, .{ 324, 282 }, .{ 324, 341 }, .{ 278, 392 }, .{ 230, 392 }, .{ 180, 392 }, .{ 135, 358 },
        .{ 131, 320 }, .{ 55, 327 },  .{ 74, 448 },  .{ 231, 448 }, .{ 314, 448 }, .{ 398, 373 }, .{ 398, 301 },
        .{ 398, 114 }, .{ 398, 82 },  .{ 415, 49 },  .{ 439, 49 },  .{ 450, 49 },  .{ 463, 52 },  .{ 463, 6 },
        .{ 435, 0 },   .{ 406, 0 },   .{ 366, 0 },   .{ 328, 44 },  .{ 326, 91 },  .{ 324, 91 },  .{ 296, 41 },
        .{ 221, 0 },   .{ 185, 55 },  .{ 225, 55 },  .{ 288, 87 },  .{ 324, 143 }, .{ 324, 173 }, .{ 324, 205 },
        .{ 244, 204 }, .{ 193, 203 }, .{ 139, 186 }, .{ 111, 150 }, .{ 111, 121 }, .{ 111, 89 },  .{ 150, 55 },
    } },
    .{ .glyph = 51, .ppem = 16, .points = &.{
        .{ 629, 541 }, .{ 629, 434 }, .{ 499, 308 }, .{ 387, 308 }, .{ 180, 308 }, .{ 180, 0 },
        .{ 84, 0 },    .{ 84, 768 },  .{ 381, 768 }, .{ 499, 768 }, .{ 629, 649 }, .{ 533, 540 },
        .{ 533, 691 }, .{ 369, 691 }, .{ 180, 691 }, .{ 180, 384 }, .{ 373, 384 }, .{ 533, 384 },
    } },
};

test "'A' at 12 px, 'a' at 13 and 'P' at 16 land where FreeType puts them" {
    const fonts = @import("infrastructure/ui/gfx/font/font.zig");

    const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
    const font: fonts.Font = try .parse(embedded.regular);

    const hinters = @import("infrastructure/ui/gfx/font/hint/hinter.zig");
    var hinter = (try hinters.Hinter.init(gpa, &font)) orelse return error.NoHinting;
    defer hinter.deinit(gpa);

    const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
    var out: outlines.Outline = .{};
    defer out.deinit(gpa);
    for (cases) |case| {
        try std.testing.expect(try hinter.outline(gpa, case.glyph, case.ppem * 64, &out));
        var points: [64][2]i32 = undefined;
        for (out.points.items, 0..) |point, n| points[n] = .{ @intFromFloat(point.x * 64), @intFromFloat(point.y * 64) };
        try std.testing.expectEqualSlices([2]i32, case.points, points[0..out.points.items.len]);
    }
}
