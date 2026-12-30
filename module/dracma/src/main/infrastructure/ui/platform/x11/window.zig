//! Draws the X11 window: the app's commands, with the CPU backend, only where they differ from the frame before, in
//! the session's memory, then copies those rectangles to the server. The window manager draws the frame.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const glyph_cache = @import("infrastructure/ui/gfx/glyphs.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");

/// The glyph atlas: 512 × 512 holds the app's text at a size or two.
const atlas_side = 512;
/// What each changed rectangle is cleared with before the commands are drawn over it: opaque white.
const background: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

/// What drawing the X11 window keeps between frames: the fonts, the glyphs and the list last shown.
pub const Window = struct {
    gpa: Allocator,
    font_list: [2]fonts.Font,
    glyphs: glyph_cache.Glyphs,
    /// The list of the frame on the screen, to see what the next one changes.
    previous: std.ArrayList(commands.Command) = .empty,

    /// In place: the glyph cache points to the fonts.
    pub fn init(self: *Window, gpa: Allocator) !void {
        const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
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

        const damage = @import("infrastructure/ui/gfx/damage.zig");
        try damage.diff(scratch, self.previous.items, frame, target.surface.rect(), .{}, &dirty);
        if (dirty.items.len == 0) return;

        const cpu = @import("infrastructure/ui/gfx/cpu/render.zig");

        const pictures = @import("infrastructure/ui/gfx/images.zig");
        cpu.render(target.surface, frame, dirty.items, .{ .glyphs = self.glyphs.source(), .images = pictures.source(), .background = background });
        try images.put(session, dirty.items);
        self.previous.clearRetainingCapacity();
        try self.previous.appendSlice(self.gpa, frame);
    }
};
