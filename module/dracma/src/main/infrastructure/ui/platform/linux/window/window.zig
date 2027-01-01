//! The functions of `platform/linux/window`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const types = @import("infrastructure/ui/platform/linux/window/types.zig");
const Window = types.Window;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.platform.linux.window";

/// The size of the title, in logical pixels.
const title_size = 13;
/// The glyph atlas: 512 × 512 holds the title and the app's text at a size or two.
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

/// Draws `app` (physical pixels, inside `session.content()`) and shows it; nothing is shown when nothing changed,
/// and nothing is drawn when the compositor holds both buffers (the session then sends `redraw`).
pub fn present(self: *Window, session: *sessions.Session, scratch: Allocator, app: []const commands.Command) !void {
    const time = @import("commons/time.zig");
    var watch: time.clock.Stopwatch = .start();
    const target = try session.acquire() orelse {
        watch.verbose(module_name, "frame skipped, the compositor holds both buffers", .{});
        return;
    };
    const acquired = watch.lap();
    if (target.fresh) self.previous.clearRetainingCapacity();
    self.glyphs.beginFrame();
    const list = try compose(self, session, scratch, app);
    var dirty: std.ArrayList(commands.Rect) = .empty;

    const damage = @import("infrastructure/ui/gfx.zig").damage;
    try damage.diff(scratch, self.previous.items, list, target.surface.rect(), .{}, &dirty);
    if (dirty.items.len == 0) return;
    const compared = watch.lap();

    const cpu = @import("infrastructure/ui/gfx.zig").cpu.render;

    const pictures = @import("infrastructure/ui/gfx.zig").images;
    cpu.render(target.surface, list, dirty.items, .{ .glyphs = self.glyphs.source(), .images = pictures.source(), .background = background });
    try session.commit(target, dirty.items);
    self.previous.clearRetainingCapacity();
    try self.previous.appendSlice(self.gpa, list);
    var area: i64 = 0;
    for (dirty.items) |rect| area += rect.area();
    const shown = .{ acquired, compared, area, list.len };
    watch.verbose(module_name, "frame: buffer in {d} us, diff in {d} us, {d} pixels of {d} commands painted", shown);
}

/// The decoration, then the app's commands clipped to what is left for it.
fn compose(self: *Window, session: *sessions.Session, scratch: Allocator, app: []const commands.Command) ![]const commands.Command {
    var list: commands.List = .empty;
    if (session.decorated()) try decorate(self, &list, session, scratch);
    try list.pushClip(scratch, session.content());
    try list.commands.appendSlice(scratch, app);
    try list.popClip(scratch);
    return list.finish();
}

fn decorate(self: *Window, list: *commands.List, session: *sessions.Session, scratch: Allocator) !void {
    const frame = session.geometry.frame();
    const scale = session.geometry.scale;

    const layouts = @import("infrastructure/ui/gfx.zig").layout;
    const style: layouts.Style = .{ .font = @enumFromInt(0), .size = title_size * 64, .scale = scale };

    const decoration = @import("infrastructure/ui/platform/linux/decoration.zig");
    const options: layouts.Options = .{ .max_width = decoration.titleWidth(frame, scale), .wrap = false };
    const laid = try layouts.layout(scratch, &self.font_list[0], style, session.options.title, options);
    try decoration.build(list, scratch, .{ .frame = frame, .scale = scale, .hover = session.pointer.hover }, .{ .laid = laid, .style = style });
}
