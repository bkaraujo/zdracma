//! Draws the X11 window: the app's commands, with the CPU backend, only where they differ from the frame before, in
//! the session's memory, then copies those rectangles to the server. The window manager draws the frame.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const damage = @import("gfx/damage.zig");
const cpu = @import("gfx/cpu/render.zig");
const sources = @import("gfx/sources.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const glyph_cache = @import("gfx/glyphs.zig");
const images = @import("platform/x11/image.zig");
const sessions = @import("platform/x11/session.zig");
const Allocator = std.mem.Allocator;

/// The glyph atlas: 512 × 512 holds the app's text at a size or two.
const atlas_side = 512;
const background: commands.Color = .{ .r = 255, .g = 255, .b = 255, .a = 255 };

pub const Window = struct {
    gpa: Allocator,
    font_list: [2]fonts.Font,
    glyphs: glyph_cache.Glyphs,
    /// The list of the frame on the screen, to see what the next one changes.
    previous: std.ArrayList(commands.Command) = .empty,

    /// In place: the glyph cache points to the fonts.
    pub fn init(self: *Window, gpa: Allocator) !void {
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
        const target = try images.acquire(session) orelse return;
        if (target.fresh) self.previous.clearRetainingCapacity();
        self.glyphs.beginFrame();
        var list: commands.List = .empty;
        try list.pushClip(scratch, content(session));
        try list.commands.appendSlice(scratch, app);
        try list.popClip(scratch);
        const frame = try list.finish();
        var dirty: std.ArrayList(commands.Rect) = .empty;
        try damage.diff(scratch, self.previous.items, frame, target.surface.rect(), .{}, &dirty);
        if (dirty.items.len == 0) return;
        cpu.render(target.surface, frame, dirty.items, .{ .glyphs = self.glyphs.source(), .images = none, .background = background });
        try images.put(session, dirty.items);
        self.previous.clearRetainingCapacity();
        try self.previous.appendSlice(self.gpa, frame);
    }
};

fn noPixels(_: *anyopaque, _: commands.ImageId) ?sources.ImagePixels {
    return null;
}

var nothing: u8 = 0;

/// The app has no images yet.
const none: sources.ImageSource = .{ .context = &nothing, .pixelsFn = noPixels };
