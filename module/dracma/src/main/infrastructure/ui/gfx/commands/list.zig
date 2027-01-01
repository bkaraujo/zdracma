//! The methods of `List`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands_of = @import("infrastructure/ui/gfx/commands/commands.zig");
const types = @import("infrastructure/ui/gfx/commands/types.zig");
const Border = types.Border;
const Command = types.Command;
const Error = types.Error;
const Fill = types.Fill;
const Glyph = types.Glyph;
const Image = types.Image;
const Line = types.Line;
const List = types.List;
const Rect = types.Rect;

/// Deepest clip a list may open: the backend keeps them on a fixed stack.
pub const max_depth = 32;

pub fn fill(self: *List, scratch: Allocator, value: Fill) (Error || Allocator.Error)!void {
    try commands_of.checked(value.rect);
    if (value.rect.isEmpty() or value.color.a == 0) return;
    var limited = value;
    limited.radius = @min(value.radius, commands_of.halfSide(value.rect));
    try self.commands.append(scratch, .{ .fill = limited });
}

/// A border as wide as half the rectangle is a fill.
pub fn border(self: *List, scratch: Allocator, value: Border) (Error || Allocator.Error)!void {
    try commands_of.checked(value.rect);
    if (value.rect.isEmpty() or value.color.a == 0 or value.width == 0) return;
    const radius = @min(value.radius, commands_of.halfSide(value.rect));
    if (value.width >= commands_of.halfSide(value.rect)) return self.fill(scratch, .{ .rect = value.rect, .radius = radius, .color = value.color });
    var limited = value;
    limited.radius = radius;
    try self.commands.append(scratch, .{ .border = limited });
}

pub fn line(self: *List, scratch: Allocator, value: Line) Allocator.Error!void {
    const still = value.from.x == value.to.x and value.from.y == value.to.y;
    if (still or value.width <= 0 or value.color.a == 0) return;
    try self.commands.append(scratch, .{ .line = value });
}

pub fn glyph(self: *List, scratch: Allocator, value: Glyph) (Error || Allocator.Error)!void {
    try commands_of.checked(value.bounds);
    if (value.bounds.isEmpty() or value.color.a == 0) return;
    try self.commands.append(scratch, .{ .glyph = value });
}

pub fn image(self: *List, scratch: Allocator, value: Image) (Error || Allocator.Error)!void {
    try commands_of.checked(value.dest);
    if (value.dest.isEmpty()) return;
    try self.commands.append(scratch, .{ .image = value });
}

/// Intersects the clip open; an empty one hides everything inside.
pub fn pushClip(self: *List, scratch: Allocator, rect: Rect) (Error || Allocator.Error)!void {
    try commands_of.checked(rect);
    if (self.depth >= max_depth) return error.ClipTooDeep;
    try self.commands.append(scratch, .{ .push_clip = rect });
    self.depth += 1;
}

pub fn popClip(self: *List, scratch: Allocator) (Error || Allocator.Error)!void {
    if (self.depth == 0) return error.UnbalancedClip;
    try self.commands.append(scratch, .pop_clip);
    self.depth -= 1;
}

/// The commands, with every clip closed.
pub fn finish(self: *const List) Error![]const Command {
    if (self.depth != 0) return error.UnbalancedClip;
    return self.commands.items;
}
