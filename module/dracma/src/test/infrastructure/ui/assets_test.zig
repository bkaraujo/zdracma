//! What the app draws of its own: the icons of the theme's choice (Font Awesome Free) and the logo.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const images = @import("infrastructure/ui/gfx/images.zig");

test "each icon is closed contours inside its square; a glyph that is no icon is an error" {
    const outlines = @import("infrastructure/ui/gfx/font/outline.zig");
    var outline: outlines.Outline = .{};
    defer outline.deinit(gpa);

    const icons = @import("infrastructure/ui/gfx/icons.zig");
    for (std.enums.values(icons.Icon)) |icon| {
        try icons.outline(gpa, @intFromEnum(icon), &outline);
        try expect(outline.contour_ends.items.len > 0);
        try equal(outline.points.items.len, outline.contour_ends.items[outline.contour_ends.items.len - 1] + 1);
        for (outline.points.items) |point| try expect(point.x >= -1 and point.x <= icons.units_per_em + 1);
    }
    try std.testing.expectError(error.UnknownIcon, icons.outline(gpa, 99, &outline));
    try std.testing.expectError(error.UnknownIcon, icons.outlineOf(gpa, "no-such-icon", &outline));
    try icons.outlineOf(gpa, "home", &outline);
    try expect(outline.contour_ends.items.len > 0);
}

test "the logo is a square of premultiplied pixels; any other image is not the app's" {
    const logo = images.pixels(images.logo) orelse return error.NoLogo;
    try equal(@as(usize, images.side * images.side), logo.pixels.len);
    for (logo.pixels) |pixel| {
        const alpha = pixel >> 24;
        try expect((pixel >> 16 & 0xff) <= alpha and (pixel >> 8 & 0xff) <= alpha and (pixel & 0xff) <= alpha);
    }
    try equal(@as(?@TypeOf(logo), null), images.pixels(@enumFromInt(2)));
    try expect(images.source().pixels(images.logo) != null);
}

test "premultiplied: each channel times its alpha" {
    var into: [2]u32 = undefined;
    images.premultiply(&.{ 255, 128, 0, 255, 200, 100, 50, 128 }, &into);
    try equal(@as(u32, 0xffff8000), into[0]);
    try equal(@as(u32, 0x80643219), into[1]);
}
