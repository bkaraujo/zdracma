//! A list that only describes the rows in sight: `begin` says which rows to describe (each a part keyed by its index,
//! `row` pixels high), `end` closes it. The wheel over it scrolls; the offset is the app's (`Scroll`), so the list keeps
//! its place across frames.
const std = @import("std");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const Ui = uis.Ui;

pub const Scroll = struct { offset: i32 = 0 };

/// The rows to describe, `first` to before `end`.
pub const Range = struct { first: usize, end: usize };

pub const Options = struct { height: uis.Size = .{ .grow = 1 }, width: uis.Size = .{ .grow = 1 } };

// parameters: 6
pub fn begin(ui: *Ui, theme: *const themes.Theme, key: uis.Key, scroll: *Scroll, rows: Rows, options: Options) !Range {
    const id = try ui.open(key, .{ .width = options.width, .height = options.height });
    try ui.paint(.{ .fill = .{ .color = theme.palette.surface } });
    ui.clip();
    const seen = if (ui.rectOf(id)) |rect| rect.h else ui.bounds().h;
    return range(ui, id, scroll, rows, seen);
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
