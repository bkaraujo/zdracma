const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const platforms = @import("infrastructure/ui/platform/app.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const applications = @import("infrastructure/ui/shell/app.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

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
    font_list: [2]fonts.Font,
    application: applications.Application,
    arena: std.heap.ArenaAllocator,
    clipboard: Clipboard = .{},

    fn init(self: *Fixture) !void {
        const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
        self.* = .{ .font_list = .{ try .parse(embedded.regular), try .parse(embedded.bold) }, .application = .init(gpa), .arena = .init(gpa) };
        self.application.shell.screen = .settings;
        try self.application.preferences.load(null, self.arena.allocator());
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
        const frame: platforms.Frame = .{ .area = .{ .x = 0, .y = 0, .w = 1280, .h = 800 }, .scale = 120, .fonts = &self.font_list };
        return self.application.app().draw(self.arena.allocator(), frame);
    }

    fn at(self: *Fixture, id: uis.Id) [2]i32 {
        const where = self.application.ui.rectOf(id) orelse commands.Rect.empty;
        return .{ where.x + 4, where.y + @divFloor(where.h, 2) };
    }

    fn click(self: *Fixture, id: uis.Id) !void {
        const where = self.at(id);
        _ = try self.event(.{ .pointer_motion = .{ .x = where[0], .y = where[1] } });
        _ = try self.event(.{ .button = .{ .button = .left, .pressed = true, .x = where[0], .y = where[1], .modifiers = .{} } });
        _ = try self.draw();
        _ = try self.event(.{ .button = .{ .button = .left, .pressed = false, .x = where[0], .y = where[1], .modifiers = .{} } });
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

const shell = uis.Id.root.child("shell");
const notices = shell.child("main").child("content").child("notices");
const places = notices.child("places").at(0);

test "a move of the pointer asks for a frame only when the part under it changes, or in a drag" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.draw();
    const save = fixture.at(places.at(1));
    const open = fixture.at(places.at(2));
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = save[0], .y = save[1] } }));
    _ = try fixture.draw();
    const hover = fixture.application.ui.hover;
    try equal(places.at(1), hover);
    for (1..4) |step| {
        const x = save[0] + @as(i32, @intCast(step));
        try expect(!try fixture.event(.{ .pointer_motion = .{ .x = x, .y = save[1] } }));
    }
    // Kept as one, for the next frame.
    try equal(@as(usize, 1), fixture.application.queue.held.items.len);
    _ = try fixture.draw();
    try equal([2]i32{ save[0] + 3, save[1] }, fixture.application.ui.input.pointer.?);
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = open[0], .y = open[1] } }));
    _ = try fixture.draw();
    try expect(try fixture.event(.pointer_leave));
    _ = try fixture.draw();
    try expect(!try fixture.event(.pointer_leave));
    // Held, every move counts; the first one after an act too.
    try expect(try fixture.event(.{ .button = .{ .button = .left, .pressed = true, .x = save[0], .y = save[1], .modifiers = .{} } }));
    _ = try fixture.draw();
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 1, .y = save[1] } }));
    _ = try fixture.draw();
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 2, .y = save[1] } }));
    try expect(try fixture.event(.{ .button = .{ .button = .left, .pressed = false, .x = save[0], .y = save[1], .modifiers = .{} } }));
    _ = try fixture.draw();
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 1, .y = save[1] } }));
    _ = try fixture.draw();
    try expect(!try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 2, .y = save[1] } }));
    // An act and a move in the same frame: the next move still draws.
    _ = try fixture.event(.{ .key = .{ .key = .escape, .pressed = true } });
    _ = try fixture.event(.{ .key = .{ .key = .escape, .pressed = true } });
    _ = try fixture.event(.{ .button = .{ .button = .left, .pressed = false, .x = save[0], .y = save[1], .modifiers = .{} } });
    _ = try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 1, .y = save[1] } });
    _ = try fixture.draw();
    try expect(try fixture.event(.{ .pointer_motion = .{ .x = save[0] + 2, .y = save[1] } }));
}

test "a frame paints the screen; a click on its buttons acts" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    const list = try fixture.draw();
    try expect(list.len > 4);
    try equal(std.meta.Tag(commands.Command).fill, std.meta.activeTag(list[0]));
    try fixture.click(places.at(1));
    try equal(@as(u8, 1), fixture.application.preferences.place);
    try fixture.click(notices.child("actions").child("save"));
    try equal(@as(u8, 1), fixture.application.preferences.toasts.count);
}

fn key(fixture: *Fixture, which: events.Key, modifiers: events.Modifiers) !void {
    _ = try fixture.event(.{ .key = .{ .key = which, .pressed = true, .modifiers = modifiers } });
    _ = try fixture.draw();
}

test "the form: Enter in the field, the clipboard through the host" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.draw();
    const preferences = &fixture.application.preferences;
    preferences.seconds.clear();
    fixture.application.ui.focus = notices.child("seconds");
    var text: events.Text = .{};
    text.len = 2;
    @memcpy(text.bytes[0..2], "12");
    _ = try fixture.event(.{ .text = text });
    _ = try fixture.draw();
    try key(&fixture, .enter, .{});
    try equal(@as(u8, 12), preferences.settings.of(.DURATION_TOAST));
    try equal(@as(u8, 1), preferences.toasts.count);
    _ = try fixture.event(.{ .key = .{ .key = .character, .codepoint = 'a', .pressed = true, .modifiers = .{ .control = true } } });
    _ = try fixture.draw();
    _ = try fixture.event(.{ .key = .{ .key = .character, .codepoint = 'c', .pressed = true, .modifiers = .{ .control = true } } });
    _ = try fixture.draw();
    try equal(@as(usize, 2), fixture.clipboard.copied);
    _ = try fixture.event(.{ .key = .{ .key = .character, .codepoint = 'v', .pressed = true, .modifiers = .{ .control = true } } });
    _ = try fixture.draw();
    try equal(@as(usize, 1), fixture.clipboard.pasted);
}

test "without a host the clipboard's requests are dropped" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    try fixture.application.preferences.seconds.set("9");
    _ = try fixture.draw();
    fixture.application.ui.focus = notices.child("seconds");
    try fixture.application.ui.feed(.{ .key = .{ .key = .character, .codepoint = 'a', .modifiers = .{ .control = true } } });
    try fixture.application.ui.feed(.{ .key = .{ .key = .character, .codepoint = 'c', .modifiers = .{ .control = true } } });
    _ = try fixture.draw();
    try equal(@as(usize, 0), fixture.clipboard.copied);
}

test "the host reaches the clipboard" {
    var clipboard: Clipboard = .{};
    const host = clipboard.host();
    try expect(try host.copy("abc"));
    try host.paste();
    try equal(@as(usize, 3), clipboard.copied);
    try equal(@as(usize, 1), clipboard.pasted);
}

test "the menu's foot switches between light, dark and the system's, by icons" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    const scheme = shell.child("side").child("footer").child("scheme");
    _ = try fixture.draw();
    try fixture.click(scheme.child("dark"));
    try equal(themes.Scheme.dark, fixture.application.shell.scheme());
    try std.testing.expectEqualStrings("Tema alterado", fixture.application.preferences.toasts.text(0));
    _ = try fixture.draw();
    try equal(@as(u8, 0x11), fixture.application.theme.palette.background.r);
    try fixture.click(scheme.child("light"));
    try equal(themes.Scheme.light, fixture.application.shell.scheme());
    fixture.application.shell.system = .dark;
    try fixture.click(scheme.child("system"));

    const shells = @import("infrastructure/ui/shell/shell.zig");
    try equal(shells.Choice.system, fixture.application.shell.choice);
    try equal(themes.Scheme.dark, fixture.application.shell.scheme());
    fixture.application.shell.system = .light;
    try equal(themes.Scheme.light, fixture.application.shell.scheme());
}

test "what a click changes shows in that same frame, not only on the next event" {
    var fixture: Fixture = undefined;
    try fixture.init();
    defer fixture.deinit();
    _ = try fixture.draw();
    try fixture.click(shell.child("side").child("footer").child("scheme").child("dark"));
    try equal(themes.dark.palette.background, fixture.application.theme.palette.background);
}
