//! A list that only describes the rows in sight: `begin` says which rows to describe (each a part keyed by its index,
//! `row` pixels high), `end` closes it. The wheel over it scrolls; the offset is the app's (`Scroll`), so the list keeps
//! its place across frames. With `bar`, a scroll bar always in sight at its right (the rows leave it room): its thumb
//! shows which rows are in sight, the whole track when all fit, and a click or a drag on it moves the list.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;


/// How far down a list is scrolled, in physical pixels; the app keeps it between frames.
pub const Scroll = struct { offset: i32 = 0 };

/// The rows to describe, `first` to before `end`.
pub const Range = struct { first: usize, end: usize };

/// The size of the list, and whether it has a scroll bar (it is then closed with `endBar`) and a border.
pub const Options = struct { height: uis.Size = .{ .grow = 1 }, width: uis.Size = .{ .grow = 1 }, bar: bool = false, border: bool = false };

/// The width of the scroll bar, logical pixels.
pub const bar_width = 10;

// parameters: 6
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, scroll: *Scroll, rows: Rows, options: Options) !Range {
    if (options.bar) return barred(ui, theme, key, scroll, rows, options);
    const id = try ui.open(key, .{ .width = options.width, .height = options.height });
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface } });
    if (options.border) try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    ui.clip();
    const seen = if (ui.rectOf(id)) |rect| rect.h else ui.bounds().h;
    return range(ui, id, scroll, rows, seen);
}

/// The list with its scroll bar: the bar goes first (a drag moves the rows of this very frame), then the rows, in a
/// part of their own ("rows") that leaves the bar its room; `endBar` closes both.
// parameters: 6
fn barred(ui: *Ui, theme: *const themes.Theme, key: uis.Key, scroll: *Scroll, rows: Rows, options: Options) !Range {
    const room: uis.Insets = .{ .right = ui.px(bar_width) };
    const id = try ui.open(key, .{ .width = options.width, .height = options.height, .padding = room });
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface } });
    if (options.border) try ui.paint(.{ .border = .{ .color = theme.palette.border, .radius = theme.radius } });
    ui.clip();
    const seen = if (ui.rectOf(id)) |rect| rect.h else ui.bounds().h;
    try bar(ui, theme, scroll, rows, seen);
    _ = try ui.open(.{ .name = "rows" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 } });
    ui.clip();
    return range(ui, id, scroll, rows, seen);
}

/// The scroll bar, over the list's right edge (out of the flow of the rows, so the scroll does not move it).
// parameters: 5
fn bar(ui: *Ui, theme: *const themes.Theme, scroll: *Scroll, rows: Rows, seen: i32) !void {
    _ = try ui.open(.{ .name = "bar" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .justify = .end, .layer = true });
    const width = @max(ui.px(bar_width), 1);
    const id = try ui.leaf(.{ .name = "track" }, .{ .width = .{ .fixed = width }, .height = .{ .grow = 1 } });
    const total: i64 = @as(i64, @intCast(rows.count)) * @max(rows.height, 1);
    if ((try ui.interact(.{})).held) drag(ui, id, scroll, total, seen);
    try ui.paint(.{ .fill = .{ .color = theme.palette.stripe } });
    const span = thumbOf(scroll.offset, total, seen, if (ui.rectOf(id)) |rect| rect.h else seen);
    try ui.paint(.{ .patch = .{ .span = span, .color = theme.palette.pressed, .radius = @intCast(@divFloor(width, 2)) } });
    try ui.close();
}

/// Where the thumb goes on the track, in fractions of it: the part of the rows in sight, never shorter than 24
/// logical pixels of a track `track` high; the whole of it when the rows fit.
pub fn thumbOf(offset: i32, total: i64, seen: i32, track: i32) uis.Span {
    if (total <= seen or track <= 0) return .{ .left = 0, .top = 0, .right = 1, .bottom = 1 };
    const whole: f32 = @floatFromInt(total);
    const least = @min(24 / @as(f32, @floatFromInt(track)), 1);
    const length = @max(@as(f32, @floatFromInt(seen)) / whole, least);
    const top = @as(f32, @floatFromInt(offset)) / @as(f32, @floatFromInt(total - seen)) * (1 - length);
    return .{ .left = 0, .top = top, .right = 1, .bottom = top + length };
}

// parameters: 5
// coverage: off
/// The rows centered where the pointer holds the bar (a held bar was there, and so was the pointer).
fn drag(ui: *const Ui, id: uis.Id, scroll: *Scroll, total: i64, seen: i32) void {
    const rect = ui.rectOf(id) orelse return;
    const pointer = ui.input.pointer orelse return;
    const middle = @divFloor(@as(i64, pointer[1] - rect.y) * total, @max(rect.h, 1)) - @divFloor(seen, 2);
    scroll.offset = @intCast(std.math.clamp(middle, 0, @max(total - seen, 0)));
}

/// How many rows and how high each is (physical pixels).
pub const Rows = struct { count: usize, height: i32 };

fn range(ui: *Ui, id: uis.Id, scroll: *Scroll, rows: Rows, seen: i32) Range {
    const height: i64 = @max(rows.height, 1);
    const total: i64 = @as(i64, @intCast(rows.count)) * height;
    const wheel = ui.takeScroll(id)[1];
    const limit: i64 = @max(total - seen, 0);
    scroll.offset = @intCast(std.math.clamp(@as(i64, scroll.offset) + wheel, 0, limit));
    const first: usize = @intCast(@divFloor(scroll.offset, height));
    const last: usize = @intCast(@divFloor(@as(i64, scroll.offset) + seen + height - 1, height));
    ui.shape().scroll = .{ 0, @intCast(scroll.offset - @as(i64, @intCast(first)) * height) };
    return .{ .first = first, .end = @min(last, rows.count) };
}

/// Scrolls the least so `index` is in sight (a row chosen with the keyboard).
pub fn reveal(scroll: *Scroll, index: usize, rows: Rows, seen: i32) void {
    const top: i64 = @as(i64, @intCast(index)) * rows.height;
    if (top < scroll.offset) scroll.offset = @intCast(top);
    if (top + rows.height > @as(i64, scroll.offset) + seen) scroll.offset = @intCast(top + rows.height - seen);
}

pub fn end(ui: *Ui) !void {
    try ui.close();
}

/// Closes a list opened with `bar`.
pub fn endBar(ui: *Ui) !void {
    try ui.close();
    try ui.close();
}
