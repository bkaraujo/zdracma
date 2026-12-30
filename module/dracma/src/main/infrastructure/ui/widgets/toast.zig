//! The notices of what was done (toasts): a few lines over the screen, along the top or the bottom of the window, each
//! gone when its time is over or when its "x" is clicked; the line at its foot shrinks to the left as the time goes.
//! They hold no focus. Describe them last, at the root, after any dialog, so that they show over it.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// The most that can show at once, whatever the setting.
pub const max = 5;
/// The bytes kept of a notice's text.
pub const capacity = 120;

/// Where on the window: 1 to 3 along the top, left to right; 4 to 6 along the bottom.
pub const Place = enum(u8) { top_left = 1, top, top_right, bottom_left, bottom, bottom_right };

/// The least between two frames of the line of the time (milliseconds), and the most steps it takes to its end: the
/// whole screen is described again on each.
const frame_ms = 33;
const steps = 200;

/// One notice: a copy of its text, and when it showed and goes (milliseconds, the time of the frames).
const Notice = struct {
    text: [capacity]u8 = undefined,
    len: u8 = 0,
    since: i64 = 0,
    until: i64 = 0,

    /// How much of its time is left at `now`: 1 when it shows, 0 when it goes.
    fn left(self: *const Notice, now: i64) f32 {
        const whole: f32 = @floatFromInt(@max(self.until - self.since, 1));
        return std.math.clamp(@as(f32, @floatFromInt(self.until - now)) / whole, 0, 1);
    }
};

/// The notices showing, the oldest first, and the settings they follow. It allocates nothing.
pub const Toasts = struct {
    list: [max]Notice = @splat(.{}),
    count: u8 = 0,
    /// How long each one shows (milliseconds), how many at once and where.
    duration: i64 = 3000,
    limit: u8 = 3,
    place: Place = .bottom_right,

    /// Takes the settings: the seconds a notice shows, how many show at once and where. Past the new limit, the
    /// oldest go.
    pub fn configure(self: *Toasts, seconds: u8, limit: u8, place: u8) void {
        self.duration = @as(i64, seconds) * 1000;
        self.limit = std.math.clamp(limit, 1, max);
        self.place = std.enums.fromInt(Place, place) orelse .bottom_right;
        while (self.count > self.limit) self.drop(0);
    }

    /// Shows `text` from `now` (milliseconds); past the limit the oldest goes.
    pub fn push(self: *Toasts, line: []const u8, now: i64) void {
        while (self.count >= self.limit) self.drop(0);
        var notice: Notice = .{ .since = now, .until = now + self.duration };
        const kept = cut(line, capacity);
        @memcpy(notice.text[0..kept.len], kept);
        notice.len = @intCast(kept.len);
        self.list[self.count] = notice;
        self.count += 1;
    }

    /// Takes off those whose time is over at `now`.
    pub fn expire(self: *Toasts, now: i64) void {
        var index: u8 = 0;
        while (index < self.count) {
            if (self.list[index].until <= now) self.drop(index) else index += 1;
        }
    }

    /// When the next one goes; null with none.
    pub fn due(self: *const Toasts) ?i64 {
        var soonest: ?i64 = null;
        for (self.list[0..self.count]) |shown| soonest = @min(soonest orelse shown.until, shown.until);
        return soonest;
    }

    /// The next frame at `now`: the line of the time of one of them moves, or one goes; null with none.
    pub fn wake(self: *const Toasts, now: i64) ?i64 {
        var soonest = self.due() orelse return null;
        for (self.list[0..self.count]) |shown| {
            soonest = @min(soonest, now + @max(@divFloor(shown.until - shown.since, steps), frame_ms));
        }
        return soonest;
    }

    /// The text of the `index`th shown, the oldest first.
    pub fn text(self: *const Toasts, index: usize) []const u8 {
        return self.list[index].text[0..self.list[index].len];
    }

    pub fn describe(self: *Toasts, ui: *Ui, theme: *const themes.Theme, now: i64) !void {
        if (self.count == 0) return;
        const place = @intFromEnum(self.place);
        const cross: @FieldType(uis.Box, "cross") = switch ((place - 1) % 3) {
            0 => .start,
            1 => .center,
            else => .end,
        };
        const justify: uis.Justify = if (place <= 3) .start else .end;
        const padding: uis.Insets = .all(ui.px(theme.space.huge));
        const box: uis.Box = .{ .layer = true, .justify = justify, .cross = cross, .padding = padding, .gap = ui.px(theme.space.medium) };
        _ = try ui.open(.{ .name = "toasts" }, box);
        var closed: ?usize = null;
        for (0..self.count) |index| {
            if (try card(ui, theme, index, self.text(index), self.list[index].left(now))) closed = index;
        }
        try ui.close();
        if (closed) |index| self.drop(index);
    }

    fn drop(self: *Toasts, index: usize) void {
        std.mem.copyForwards(Notice, self.list[index .. self.count - 1], self.list[index + 1 .. self.count]);
        self.count -= 1;
    }
};

/// True when its "x" was clicked. `left`: how much of its time is left, 0 to 1.
fn card(ui: *Ui, theme: *const themes.Theme, index: usize, line: []const u8, left: f32) !bool {
    const padding: uis.Insets = .symmetric(ui.px(theme.space.large), ui.px(theme.space.medium));
    const box: uis.Box = .{ .axis = .row, .cross = .center, .gap = ui.px(theme.space.medium), .padding = padding };
    _ = try ui.open(.{ .index = index }, box);
    try ui.paint(.{ .fill = .{ .color = theme.palette.raised, .radius = theme.radius *| 2 } });
    try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius *| 2 } });
    const mark: uis.Size = .{ .fixed = ui.px(4) };
    _ = try ui.leaf(.{ .name = "mark" }, .{ .width = mark, .height = .{ .fixed = ui.px(18) } });
    try ui.paint(.{ .fill = .{ .color = theme.palette.positive, .radius = 2 } });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    try texts.label(ui, theme, .{ .name = "text" }, line, .{});
    const closed = try closing(ui, theme);
    try remaining(ui, theme, left);
    try ui.close();
    return closed;
}

/// The line of the time left, at the foot of the card, between its round corners: over it, it takes no room.
fn remaining(ui: *Ui, theme: *const themes.Theme, left: f32) !void {
    const corner: i32 = theme.radius *| 2;
    _ = try ui.open(.{ .name = "time" }, .{ .layer = true, .justify = .end, .padding = .{ .left = corner, .right = corner, .bottom = 1 } });
    _ = try ui.leaf(.{ .name = "left" }, .{ .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(3) } });
    try ui.paint(.{ .patch = .{ .span = .{ .left = 0, .top = 0, .right = left, .bottom = 1 }, .color = theme.palette.accent } });
    try ui.close();
}

/// The "x" of a notice, for the pointer alone: the keyboard stays where it was in the screen under it.
fn closing(ui: *Ui, theme: *const themes.Theme) !bool {
    const side: uis.Size = .{ .fixed = ui.px(20) };
    _ = try ui.leaf(.{ .name = "close" }, .{ .width = side, .height = side });
    const state = try ui.interact(.{});
    const color = if (state.hovered) theme.palette.text else theme.palette.muted;
    const width: u16 = @intCast(@max(ui.px(2), 1));
    const icons = @import("infrastructure/ui/widgets/icon.zig");
    for (icons.strokesOf(.close)) |stroke| try ui.paint(.{ .segment = .{ .from = stroke[0], .to = stroke[1], .width = width, .color = color } });
    return state.clicked;
}

/// The text up to `most` bytes, not cutting a character in two.
fn cut(line: []const u8, most: usize) []const u8 {
    if (line.len <= most) return line;
    var end: usize = most;
    while (end > 0 and line[end] & 0xC0 == 0x80) end -= 1;
    return line[0..end];
}

/// A line kept from one frame to the next (what a refusal said): the scratch is gone by the next frame.
pub const Note = struct {
    buffer: [240]u8 = undefined,
    len: u8 = 0,
    /// `Ui.edits` when it was first shown; null until then.
    seen: ?u32 = null,

    /// What to show: nothing once the person changed something after the line first showed (`docs/LEIAUTE.md` §2.1).
    pub fn shown(self: *Note, edits: u32) []const u8 {
        const first = self.seen orelse edits;
        self.seen = first;
        if (first != edits) self.len = 0;
        return self.text();
    }

    pub fn set(self: *Note, line: []const u8) void {
        self.seen = null;
        const kept = cut(line, self.buffer.len);
        @memcpy(self.buffer[0..kept.len], kept);
        self.len = @intCast(kept.len);
    }

    pub fn text(self: *const Note) []const u8 {
        return self.buffer[0..self.len];
    }
};
