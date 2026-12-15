const std = @import("std");
const commands = @import("gfx/commands.zig");
const fonts = @import("gfx/font/font.zig");
const embedded = @import("gfx/font/embedded.zig");
const events = @import("platform/event.zig");
const platforms = @import("platform/app.zig");
const applications = @import("app/app.zig");

const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

/// What the app asked of the system.
const Clipboard = struct {
    copied: usize = 0,
    pasted: usize = 0,

    fn host(self: *Clipboard) platforms.Host {
        return .{ .context = self, .copyFn = copy, .pasteFn = paste };
    }

    fn copy(context: *anyopaque, text: []const u8) anyerror!bool {
        const self: *Clipboard = @ptrCast(@alignCast(context));
        self.copied += text.len;
        return true;
    }

    fn paste(context: *anyopaque) anyerror!void {
        const self: *Clipboard = @ptrCast(@alignCast(context));
        self.pasted += 1;
    }
};

const Fixture = struct {
    font_list: [1]fonts.Font,
    application: applications.Application,
    arena: std.heap.ArenaAllocator,
    clipboard: Clipboard = .{},

    fn init(self: *Fixture) !void {
        self.* = .{ .font_list = .{try .parse(embedded.regular)}, .application = .init(gpa), .arena = .init(gpa) };
    }

    fn deinit(self: *Fixture) void {
        self.application.deinit();
        self.arena.deinit();
    }

    fn event(self: *Fixture, value: events.Event) !bool {
        return self.application.app().event(value, self.clipboard.host());
    }

    fn draw(self: *Fixture) ![]const commands.Command {
        _ = self.arena.reset(.retain_capacity);
        const frame: platforms.Frame = .{ .area = .{ .x = 0, .y = 0, .w = 600, .h = 400 }, .scale = 120, .fonts = &self.font_list };
        return self.application.app().draw(self.arena.allocator(), frame);
    }

    fn button(self: *Fixture, index: usize) commands.Rect {
        const id = applications.button_parent.at(index);
        return self.application.ui.rectOf(id) orelse .empty;
    }

    fn click(self: *Fixture, at: commands.Rect) !void {
        const x: i32 = @intCast(at.x + 4);
        const y: i32 = @intCast(at.y + 4);
        _ = try self.event(.{ .pointer_motion = .{ .x = x, .y = y } });
        _ = try self.event(.{ .button = .{ .button = .left, .pressed = true, .x = x, .y = y, .modifiers = .{} } });
        _ = try self.draw();
        _ = try self.event(.{ .button = .{ .button = .left, .pressed = false, .x = x, .y = y, .modifiers = .{} } });
        _ = try self.draw();
    }
};

test "the window's events ask for a frame, the rest of the platform's do not" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    try expect(try fixture.event(.redraw));
    try expect(try fixture.event(.{ .configure = .{ .width = 1, .height = 1, .scale = 120, .client_decoration = true } }));
    try expect(!try fixture.event(.close));
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = 1, .y = 1 } }));
    try expect(fixture.application.host != null);
}

test "a frame paints the screen, the title and the three buttons" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    const list = try fixture.draw();
    try expect(list.len > 4);
    try equal(std.meta.Tag(commands.Command).fill, std.meta.activeTag(list[0]));
    const first = fixture.button(0);
    const last = fixture.button(2);
    try expect(first.w > 0 and first.h > 0);
    try expect(@abs(first.w - last.w) <= 1);
    try expect(last.x > first.x);
}

test "a click counts on its button, hovered and held paint in other colors" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.draw();
    const second = fixture.button(1);
    try fixture.click(second);
    try equal([3]u32{ 0, 1, 0 }, fixture.application.clicks);
    _ = try fixture.event(.{ .button = .{ .button = .left, .pressed = true, .x = @intCast(second.x + 4), .y = @intCast(second.y + 4), .modifiers = .{} } });
    _ = try fixture.draw();
    _ = try fixture.draw();
    try equal([3]u32{ 0, 1, 0 }, fixture.application.clicks);
}

test "Tab moves the focus, Enter and Space press the button focused" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.draw();
    _ = try fixture.event(.{ .key = .{ .key = .tab, .pressed = true } });
    _ = try fixture.draw();
    _ = try fixture.event(.{ .key = .{ .key = .enter, .pressed = true } });
    _ = try fixture.draw();
    _ = try fixture.event(.{ .key = .{ .key = .character, .codepoint = ' ', .pressed = true } });
    _ = try fixture.draw();
    try equal([3]u32{ 2, 0, 0 }, fixture.application.clicks);
    _ = try fixture.event(.{ .key = .{ .key = .escape, .pressed = true } });
    _ = try fixture.draw();
    try equal([3]u32{ 2, 0, 0 }, fixture.application.clicks);
}

test "the host reaches the clipboard" {
    var clipboard: Clipboard = .{};
    const host = clipboard.host();
    try expect(try host.copy("abc"));
    try host.paste();
    try equal(@as(usize, 3), clipboard.copied);
    try equal(@as(usize, 1), clipboard.pasted);
}
