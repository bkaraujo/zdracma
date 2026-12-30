//! The whole app in a test: a book in a temporary folder (or none), frames drawn at a window's size, clicks and keys
//! through the platform's events, and a frame against its reference image.
const std = @import("std");
const gpa = std.testing.allocator;
const io = std.testing.io;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const platforms = @import("infrastructure/ui/platform/app.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const applications = @import("infrastructure/ui/shell/app.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const screens = @import("screen.zig");

pub const width = 1280;
pub const height = 800;

/// The shell's parts, by their ids.
pub const shell = uis.Id.root.child("shell");
pub const side = shell.child("side");
pub const bar = shell.child("main").child("bar");
pub const content = shell.child("main").child("content");
/// The screen's tools: period, search and action, at the top of the content.
pub const tools = content.child("tools");

pub const Desk = struct {
    screen: screens.Screen,
    application: applications.Application,
    tmp: std.testing.TmpDir,
    /// What outlives the frames: the messages.
    keep: std.heap.ArenaAllocator,
    /// The time of the frames, in milliseconds (`wait` moves it).
    now: i64 = 0,
    /// The window's size: the canvas of `check` has the default one.
    size: [2]i32 = .{ width, height },
    /// Of the window, in 1/120: 240 is twice as large.
    scale: u16 = 120,

    /// In place; with `book`, a new book in a temporary folder.
    pub fn init(self: *Desk, book: bool) !void {
        try self.screen.init(width, height);
        self.application = .init(gpa);
        self.application.start(.{ .year = 2026, .month = 12, .day = 15 });
        self.tmp = std.testing.tmpDir(.{});
        self.now = 0;
        self.size = .{ width, height };
        self.scale = 120;
        self.keep = .init(gpa);
        if (!book) return;
        const ledger: [16]u8 = @splat(7);
        const device: [16]u8 = @splat(8);

        const books = @import("infrastructure/ui/shell/book.zig");
        self.application.book = try books.Book.open(gpa, io, self.tmp.dir, self.screen.arena.allocator(), ledger, device);
    }

    pub fn deinit(self: *Desk) void {
        self.application.deinit();
        self.keep.deinit();
        self.tmp.cleanup();
        self.screen.deinit();
    }

    /// The example book and the messages of the refusals, on the screen `screen`.
    pub fn example(self: *Desk, screen: @import("infrastructure/ui/shell/shell.zig").Screen) !void {
        const book = &self.application.book.?;

        const samples = @import("infrastructure/ui/shell/sample.zig");
        try samples.fill(book, self.keep.allocator(), self.application.today);
        // Loaded by the test, not by the user: no notice.
        self.application.told = book.said;

        const messages = @import("infrastructure/config/message_files.zig");
        self.application.catalog = try messages.load(self.keep.allocator(), io, "application.yaml");
        self.application.shell.screen = screen;
        try self.draw();
        try self.draw();
    }

    pub fn draw(self: *Desk) !void {
        _ = self.screen.arena.reset(.retain_capacity);
        const area: commands.Rect = .{ .x = 0, .y = 0, .w = self.size[0], .h = self.size[1] };
        const frame: platforms.Frame = .{ .area = area, .scale = self.scale, .fonts = &self.screen.font_list, .now = self.now };
        self.screen.last = try self.application.app().draw(self.screen.arena.allocator(), frame);
    }

    /// Opens every group of the chart (the second level starts closed), then a frame.
    pub fn expand(self: *Desk) !void {
        self.application.screens.chart.tree.closed.clearRetainingCapacity();
        try self.draw();
        try self.draw();
    }


    /// Opens every group of the grids of Patrimônio, Evolução and Orçamento (the second level starts closed), then
    /// the frames.
    pub fn unfold(self: *Desk) !void {
        const chart = &self.application.book.?.ledger().chart;
        for (chart.accounts.values()) |*account| {
            const parent = chart.parentOf(account) orelse continue;
            if (chart.parentOf(parent) != null or !chart.hasChildren(account.id)) continue;
            const screens_ = &self.application.screens;
            for ([_]@TypeOf(&screens_.budget.folding){ &screens_.budget.folding, &screens_.evolution.folding, &screens_.net_worth.folding }) |folding| {
                try folding.flip(account.id);
            }
        }
        try self.draw();
        try self.draw();
    }

    /// `ms` go by, then a frame.
    pub fn wait(self: *Desk, ms: i64) !void {
        self.now += ms;
        try self.draw();
    }

    pub fn event(self: *Desk, value: events.Event) !void {
        _ = try self.application.app().event(value, null_host);
    }

    pub fn rect(self: *const Desk, id: uis.Id) commands.Rect {
        return self.application.ui.rectOf(id) orelse .empty;
    }

    /// The last notice shown; empty without one.
    pub fn notice(self: *const Desk) []const u8 {
        const toasts = &self.application.preferences.toasts;
        return if (toasts.count == 0) "" else toasts.text(toasts.count - 1);
    }

    /// A click inside the part (left, at mid height): a frame after the press, one after the release and one more
    /// (the layout of the screen it led to).
    /// Through the menu to `screen`: its group opened first, if closed; a screen of the foot directly.
    pub fn visit(self: *Desk, screen: shells.Screen) !void {
        if (screen == .settings) return self.click(side.child("footer").child("scheme").child("settings"));
        const group = shells.groupOf(screen) orelse return self.click(side.child("foot").child(@tagName(screen)));
        const menu = side.child("menu").child(@tagName(group));
        if (self.application.shell.opened != group) try self.click(menu.child("head"));
        try self.click(menu.child("items").child(@tagName(screen)));
    }

    pub fn click(self: *Desk, id: uis.Id) !void {
        const where = self.rect(id);
        if (where.w == 0) return error.NotOnScreen;
        const x = where.x + @min(6, @divFloor(where.w, 2));
        const y = where.y + @divFloor(where.h, 2);
        try self.event(.{ .pointer_motion = .{ .x = x, .y = y } });
        try self.event(.{ .button = .{ .button = .left, .pressed = true, .x = x, .y = y, .modifiers = .{} } });
        try self.draw();
        try self.event(.{ .button = .{ .button = .left, .pressed = false, .x = x, .y = y, .modifiers = .{} } });
        try self.draw();
        try self.draw();
    }

    pub fn key(self: *Desk, which: events.Key) !void {
        try self.press(which, .{});
    }

    /// `which` with `modifiers` held (Alt and an arrow).
    pub fn press(self: *Desk, which: events.Key, modifiers: events.Modifiers) !void {
        try self.event(.{ .key = .{ .key = which, .pressed = true, .modifiers = modifiers } });
        try self.draw();
        try self.draw();
    }

    /// Text typed into what has the keyboard.
    pub fn write(self: *Desk, text: []const u8) !void {
        var typed: events.Text = .{};
        typed.len = @intCast(text.len);
        @memcpy(typed.bytes[0..text.len], text);
        try self.event(.{ .text = typed });
        try self.draw();
    }

    pub fn check(self: *Desk, comptime name: []const u8, surface: surfaces.Surface) !void {
        try self.screen.check(name, surface);
    }
};

const null_host: platforms.Host = .{ .context = undefined, .copyFn = copy, .pasteFn = paste };

fn copy(_: *anyopaque, _: []const u8) anyerror!bool {
    return true;
}

fn paste(_: *anyopaque) anyerror!void {}
