//! The functions of `platform/x11/window`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const types = @import("infrastructure/ui/platform/x11/window/types.zig");
const Window = types.Window;

/// The glyph atlas: 512 × 512 holds the app's text at a size or two.
const atlas_side = 512;
/// What each changed rectangle is cleared with before the commands are drawn over it: opaque white.
const background: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

/// In place: the glyph cache points to the fonts.
pub fn init(self: *Window, gpa: Allocator) !void {
    const embedded = @import("infrastructure/ui/gfx.zig").embedded;
    self.* = .{ .gpa = gpa, .font_list = .{ try .parse(embedded.regular), try .parse(embedded.bold) }, .glyphs = undefined };
    self.glyphs = try .init(gpa, &self.font_list, atlas_side, atlas_side);
}

pub fn deinit(self: *Window) void {
    self.glyphs.deinit();
    self.previous.deinit(self.gpa);
}

/// Where the app may draw, in pixels: all of the window.
pub fn content(session: *const sessions.Session) commands.Rect {
    const size = session.size();
    return .{ .x = 0, .y = 0, .w = @intCast(size[0]), .h = @intCast(size[1]) };
}

/// Draws `app` and shows it; nothing is shown when nothing changed, and nothing is drawn while the server still
/// copies the memory (the session then sends `redraw`).
pub fn present(self: *Window, session: *sessions.Session, scratch: Allocator, app: []const commands.Command) !void {
    const images = @import("infrastructure/ui/platform/x11/image.zig");
    const target = try images.acquire(session) orelse return;
    if (target.fresh) self.previous.clearRetainingCapacity();
    self.glyphs.beginFrame();
    var list: commands.List = .empty;
    try list.pushClip(scratch, content(session));
    try list.commands.appendSlice(scratch, app);
    try list.popClip(scratch);
    const frame = try list.finish();
    var dirty: std.ArrayList(commands.Rect) = .empty;

    const damage = @import("infrastructure/ui/gfx.zig").damage;
    try damage.diff(scratch, self.previous.items, frame, target.surface.rect(), .{}, &dirty);
    if (dirty.items.len == 0) return;

    const cpu = @import("infrastructure/ui/gfx.zig").cpu.render;

    const pictures = @import("infrastructure/ui/gfx.zig").images;
    cpu.render(target.surface, frame, dirty.items, .{ .glyphs = self.glyphs.source(), .images = pictures.source(), .background = background });
    try images.put(session, dirty.items);
    self.previous.clearRetainingCapacity();
    try self.previous.appendSlice(self.gpa, frame);
}
