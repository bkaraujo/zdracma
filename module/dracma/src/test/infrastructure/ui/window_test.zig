const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const windows = @import("infrastructure/ui/platform/linux/window.zig");
const compositor = @import("support/compositor.zig");
const id = compositor.id;
const input = @import("support/input.zig");
const reference = @import("support/reference.zig");

const Fixture = struct {
    memory: compositor.Memory,
    files: input.Files,
    session: sessions.Session,
    server: compositor.Server,
    window: windows.Window,
    arena: std.heap.ArenaAllocator,

    fn init(self: *Fixture, width: i32, height: i32, scale: u32) !void {
        self.memory = .{ .gpa = gpa };
        self.files = .{};
        self.session = try .init(gpa, self.memory.source(), input.system(&self.files, null), .{ .title = "Ação R$ 1.234,56", .app_id = "app" });
        self.server = .init(gpa);
        self.arena = .init(gpa);
        try self.window.init(gpa);
        try self.session.start();
        try self.server.announceAll(&self.session);
        try self.server.say(&self.session, id.callback, 0, .{@as(u32, 0)});
        try self.server.say(&self.session, id.scale, 0, .{scale});

        const wire = @import("infrastructure/ui/platform/linux/wire.zig");
        try self.server.say(&self.session, id.toplevel, 0, .{ width, height, wire.Array{ .bytes = &.{ 4, 0, 0, 0 } } });
        try self.server.say(&self.session, id.xdg_surface, 0, .{@as(u32, 1)});
        _ = try self.server.requests(&self.session, self.arena.allocator());
    }

    fn deinit(self: *Fixture) void {
        self.window.deinit();
        self.arena.deinit();
        self.server.deinit();
        self.session.deinit();
        self.files.deinit();
    }

    /// What is in the buffer last shown.
    fn picture(self: *Fixture) surfaces.Surface {
        const size = self.session.geometry.physical();
        const each = @as(usize, size[0]) * size[1];
        const shown = self.session.buffers.last.?;
        return .{ .pixels = self.session.buffers.pixels[shown * each ..][0..each], .width = size[0], .height = size[1], .stride = size[0] };
    }

    fn present(self: *Fixture, app: []const commands.Command) !void {
        try self.window.present(&self.session, self.arena.allocator(), app);
    }
};

fn panel(arena: std.mem.Allocator, area: commands.Rect) ![]const commands.Command {
    var list: commands.List = .empty;
    try list.fill(arena, .{ .rect = area, .color = .{ .r = 250, .g = 250, .b = 252, .a = 255 } });
    const inner: commands.Rect = .{ .x = area.x + 10, .y = area.y + 10, .w = 60, .h = 30 };
    try list.fill(arena, .{ .rect = inner, .radius = 6, .color = .{ .r = 40, .g = 110, .b = 200, .a = 255 } });
    return list.finish();
}

test "the window is drawn with its bar and the app's commands, and shown" {
    var f: Fixture = undefined;
    try f.init(240, 120, 120);
    defer f.deinit();
    const app = try panel(f.arena.allocator(), f.session.content());
    try f.present(app);
    try reference.check("window_decorated", f.picture());
    const sent = try f.server.requests(&f.session, f.arena.allocator());
    try equal(@as(u16, 6), sent[sent.len - 1].opcode);
    try equal(@as(u32, id.surface), sent[sent.len - 1].object);
}

test "a frame like the one on the screen is not shown again" {
    var f: Fixture = undefined;
    try f.init(240, 120, 120);
    defer f.deinit();
    const app = try panel(f.arena.allocator(), f.session.content());
    try f.present(app);
    _ = try f.server.requests(&f.session, f.arena.allocator());
    try f.present(app);
    try equal(@as(usize, 0), (try f.server.requests(&f.session, f.arena.allocator())).len);
}

test "only what changes is drawn: the pointer over a button lights it, at 1.5 times the size" {
    var f: Fixture = undefined;
    try f.init(240, 120, 180);
    defer f.deinit();
    const app = try panel(f.arena.allocator(), f.session.content());
    try f.present(app);
    f.session.pointer.hover = .close;
    _ = try f.server.requests(&f.session, f.arena.allocator());
    try f.present(app);
    try reference.check("window_scaled_hover", f.picture());
    const sent = try f.server.requests(&f.session, f.arena.allocator());
    try equal(@as(u16, 9), sent[1].opcode);
}

test "with both buffers held nothing is drawn" {
    var f: Fixture = undefined;
    try f.init(240, 120, 120);
    defer f.deinit();
    const app = try panel(f.arena.allocator(), f.session.content());
    try f.present(app);
    f.session.pointer.hover = .close;
    try f.present(app);
    f.session.pointer.hover = .none;
    try f.present(app);
    _ = try f.server.requests(&f.session, f.arena.allocator());
    f.session.pointer.hover = .minimize;
    try f.present(app);
    try equal(@as(usize, 0), (try f.server.requests(&f.session, f.arena.allocator())).len);
}

test "a window the compositor decorates has no bar of ours" {
    var f: Fixture = undefined;
    try f.init(240, 120, 120);
    defer f.deinit();
    try f.server.say(&f.session, id.decoration, 0, .{@as(u32, 2)});
    const app = try panel(f.arena.allocator(), f.session.content());
    try f.present(app);
    try equal(@as(u32, 0xFFFAFAFC), f.picture().pixels[0]);
}
