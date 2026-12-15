//! Draws the window: the decoration of the session (when the client draws it) and the app's commands, with the CPU
//! backend, only where they differ from the frame before, in a buffer the compositor then shows.
const std = @import("std");
const commands = @import("gfx/commands.zig");
const damage = @import("gfx/damage.zig");
const cpu = @import("gfx/cpu/render.zig");
const sources = @import("gfx/sources.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const glyph_cache = @import("gfx/glyphs.zig");
const layouts = @import("gfx/text/layout.zig");
const decoration = @import("platform/linux/decoration.zig");
const sessions = @import("platform/linux/session.zig");
const Allocator = std.mem.Allocator;

/// The size of the title, in logical pixels.
const title_size = 13;
/// The glyph atlas: 512 × 512 holds the title and the app's text at a size or two.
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

    /// Draws `app` (physical pixels, inside `session.content()`) and shows it; nothing is shown when nothing changed,
    /// and nothing is drawn when the compositor holds both buffers (the session then sends `redraw`).
    pub fn present(self: *Window, session: *sessions.Session, scratch: Allocator, app: []const commands.Command) !void {
        const target = try session.acquire() orelse return;
        if (target.fresh) self.previous.clearRetainingCapacity();
        self.glyphs.beginFrame();
        const list = try self.compose(session, scratch, app);
        var dirty: std.ArrayList(commands.Rect) = .empty;
        try damage.diff(scratch, self.previous.items, list, target.surface.rect(), .{}, &dirty);
        if (dirty.items.len == 0) return;
        cpu.render(target.surface, list, dirty.items, .{ .glyphs = self.glyphs.source(), .images = none, .background = background });
        try session.commit(target, dirty.items);
        self.previous.clearRetainingCapacity();
        try self.previous.appendSlice(self.gpa, list);
    }

    /// The decoration, then the app's commands clipped to what is left for it.
    fn compose(self: *Window, session: *sessions.Session, scratch: Allocator, app: []const commands.Command) ![]const commands.Command {
        var list: commands.List = .empty;
        if (session.decorated()) try self.decorate(&list, session, scratch);
        try list.pushClip(scratch, session.content());
        try list.commands.appendSlice(scratch, app);
        try list.popClip(scratch);
        return list.finish();
    }

    fn decorate(self: *Window, list: *commands.List, session: *sessions.Session, scratch: Allocator) !void {
        const frame = session.geometry.frame();
        const scale = session.geometry.scale;
        const style: layouts.Style = .{ .font = @enumFromInt(0), .size = title_size * 64, .scale = scale };
        const options: layouts.Options = .{ .max_width = decoration.titleWidth(frame, scale), .wrap = false };
        const laid = try layouts.layout(scratch, &self.font_list[0], style, session.options.title, options);
        try decoration.build(list, scratch, .{ .frame = frame, .scale = scale, .hover = session.pointer.hover }, .{ .laid = laid, .style = style });
    }
};

fn noPixels(_: *anyopaque, _: commands.ImageId) ?sources.ImagePixels {
    return null;
}

var nothing: u8 = 0;

/// The app has no images yet.
const none: sources.ImageSource = .{ .context = &nothing, .pixelsFn = noPixels };
