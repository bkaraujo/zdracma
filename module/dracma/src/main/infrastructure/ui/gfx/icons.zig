//! The icons of Font Awesome Free the app shows, from `commons/icons.zig` (`attribution` there: CC BY 4.0), those of
//! `Icon`, of its style solid, turned into quadratic contours, y up, in a square of `units_per_em`, so the
//! glyph cache rasterizes them as glyphs of the font `font`, in the color of the command.
const std = @import("std");

const shapes = @import("commons/icons/outline.zig");
/// The side of the square of an icon, in its units.
pub const units_per_em = shapes.units_per_em;
const commands = @import("infrastructure/ui/gfx/commands.zig");
const outlines = @import("infrastructure/ui/gfx/font/outline.zig");

/// The `FontId` of the icons; no font of the platform has it.
pub const font: commands.FontId = @fromBackingInt(@intCast(255));
/// The glyph of each, as `GlyphKey.glyph`; its name is the icon's in Font Awesome.
pub const Icon = enum(u16) { sun, moon, desktop, gear, @"right-from-bracket", check, @"circle-check", clock };

/// `UnknownIcon`: a glyph that is not in `Icon`, or a name Font Awesome does not have.
pub const Error = error{UnknownIcon} || shapes.Error;

/// The contours of the icon `glyph` into `into`.
pub fn outline(gpa: std.mem.Allocator, glyph: u16, into: *outlines.Outline) Error!void {
    const icon = std.enums.fromInt(Icon, glyph) orelse return error.UnknownIcon;
    return outlineOf(gpa, @tagName(icon), into);
}

/// The contours of the solid icon `name` (or an alias of it) into `into`, cleared first.
pub fn outlineOf(gpa: std.mem.Allocator, name: []const u8, into: *outlines.Outline) Error!void {
    const awesome = @import("commons/icons.zig");
    const icon = awesome.find(.solid, name) orelse return error.UnknownIcon;
    var shape: shapes.Outline = .{};
    defer shape.deinit(gpa);
    try shapes.outline(gpa, icon.path, &shape);
    into.clear();
    for (shape.points.items) |point| try into.points.append(gpa, .{ .x = point.x, .y = point.y, .on = point.on });
    try into.contour_ends.appendSlice(gpa, shape.contour_ends.items);
}
