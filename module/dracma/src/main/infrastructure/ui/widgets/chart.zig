//! Charts drawn with fills and straight lines: bars (one value per label, below the axis when negative) and lines (one
//! or more series over the same labels). The bars' scale holds zero, the lines' fits their values; the labels go under
//! the plot.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The size of a chart; only `grouped` lets the caller choose it.
pub const Options = struct {
    /// Of the plot, logical pixels.
    height: i32 = 160,
    width: uis.Size = .{ .grow = 1 },
    /// The plot takes the height its parent leaves, in place of `height`.
    grow: bool = false,
};

/// One line: its name in the legend, a value for each label, its color.
pub const Series = struct { name: []const u8, values: []const i64, color: uis.Color };

/// The lowest and highest values, zero included, never equal.
pub const Scale = struct {
    low: i64,
    high: i64,

    pub fn of(series: []const []const i64) Scale {
        var scale: Scale = .{ .low = 0, .high = 0 };
        for (series) |values| for (values) |value| {
            scale.low = @min(scale.low, value);
            scale.high = @max(scale.high, value);
        };
        if (scale.low == scale.high) scale.high += 1;
        return scale;
    }

    /// Around the values only, with a tenth of their span spare at each end (lines need not reach zero).
    pub fn fitted(self: Scale, series: []const []const i64) Scale {
        var low: i64 = std.math.maxInt(i64);
        var high: i64 = std.math.minInt(i64);
        for (series) |values| for (values) |value| {
            low = @min(low, value);
            high = @max(high, value);
        };
        if (low >= high) return self;
        const spare = @divFloor(high - low, 10);
        return .{ .low = low - spare, .high = high + spare };
    }

    /// From the top: 0 at `high`, 1 at `low`.
    pub fn at(self: Scale, value: i64) f32 {
        const span: f32 = @floatFromInt(self.high - self.low);
        return @as(f32, @floatFromInt(self.high - value)) / span;
    }
};

// parameters: 6
/// Vertical bars, in the positive color above zero and the negative below, or all in `color`.
pub fn bars(ui: *Ui, theme: *const themes.Theme, key: uis.Key, labels: []const []const u8, values: []const i64, color: ?uis.Color) !void {
    const scale: Scale = .of(&.{values});
    try plot(ui, theme, key, .{});
    const count: f32 = @floatFromInt(@max(values.len, 1));
    const zero = scale.at(0);
    for (values, 0..) |value, index| {
        const left = (@as(f32, @floatFromInt(index)) + 0.2) / count;
        const right = (@as(f32, @floatFromInt(index)) + 0.8) / count;
        const top = @min(scale.at(value), zero);
        const bottom = @max(scale.at(value), zero);
        const fill = color orelse if (value < 0) theme.palette.negative else theme.palette.positive;
        try ui.paint(.{ .patch = .{ .span = .{ .left = left, .top = top, .right = right, .bottom = bottom }, .color = fill, .radius = 2 } });
    }
    try axis(ui, theme, zero);
    try footer(ui, theme, labels);
    try ui.close();
}

/// Each label's values of all series side by side, up from zero (a negative as zero), without a legend.
// parameters: 6
pub fn grouped(ui: *Ui, theme: *const themes.Theme, key: uis.Key, labels: []const []const u8, series: []const Series, options: Options) !void {
    var all: std.ArrayList([]const i64) = .empty;
    for (series) |one| try all.append(ui.scratch, one.values);
    const scale: Scale = .of(all.items);
    try plot(ui, theme, key, options);
    const count: f32 = @floatFromInt(@max(labels.len, 1));
    const each = 0.6 / @as(f32, @floatFromInt(@max(series.len, 1)));
    for (series, 0..) |one, place| for (one.values, 0..) |value, index| {
        const left = (@as(f32, @floatFromInt(index)) + 0.2 + each * @as(f32, @floatFromInt(place))) / count;
        const top = scale.at(@max(value, 0));
        const span: uis.Span = .{ .left = left + 0.1 * each / count, .top = top, .right = left + 0.9 * each / count, .bottom = scale.at(0) };
        try ui.paint(.{ .patch = .{ .span = span, .color = one.color, .radius = 3 } });
    };
    try axis(ui, theme, scale.at(0));
    try footer(ui, theme, labels);
    try ui.close();
}

/// Each label's values of all series, one on another (only the positive), and a dashed line at `average`.
// parameters: 6
pub fn stacked(ui: *Ui, theme: *const themes.Theme, key: uis.Key, labels: []const []const u8, series: []const Series, average: i64) !void {
    const totals = try ui.scratch.alloc(i64, labels.len);
    @memset(totals, 0);
    for (series) |one| for (totals, one.values) |*total, value| {
        total.* += @max(value, 0);
    };
    const scale: Scale = .of(&.{ totals, &.{average} });
    try plot(ui, theme, key, .{});
    const count: f32 = @floatFromInt(@max(labels.len, 1));
    @memset(totals, 0);
    for (series) |one| for (totals, one.values, 0..) |*total, value, index| {
        const below = total.*;
        total.* += @max(value, 0);
        const left = (@as(f32, @floatFromInt(index)) + 0.2) / count;
        const right = (@as(f32, @floatFromInt(index)) + 0.8) / count;
        const span: uis.Span = .{ .left = left, .top = scale.at(total.*), .right = right, .bottom = scale.at(below) };
        try ui.paint(.{ .patch = .{ .span = span, .color = one.color } });
    };
    try axis(ui, theme, scale.at(0));
    try dashed(ui, theme, scale.at(average));
    try footer(ui, theme, labels);
    try legend(ui, theme, series);
    try ui.close();
}

/// A dashed line across the plot at `y`.
fn dashed(ui: *Ui, theme: *const themes.Theme, y: f32) !void {
    const width: u16 = @intCast(@max(ui.px(1), 1));
    const dashes: f32 = 60;
    for (0..60) |index| {
        const from = @as(f32, @floatFromInt(index)) / dashes;
        try ui.paint(.{ .segment = .{ .from = .{ from, y }, .to = .{ from + 0.5 / dashes, y }, .width = width, .color = theme.palette.text } });
    }
}

/// Each series as straight lines between its points, centered over the labels, and a legend.
pub fn lines(ui: *Ui, theme: *const themes.Theme, key: uis.Key, labels: []const []const u8, series: []const Series) !void {
    var all: std.ArrayList([]const i64) = .empty;
    for (series) |line| try all.append(ui.scratch, line.values);
    const scale = Scale.of(all.items).fitted(all.items);
    try plot(ui, theme, key, .{});
    try axis(ui, theme, 1);
    const width: u16 = @intCast(@max(ui.px(2), 1));
    for (series) |line| {
        const count: f32 = @floatFromInt(@max(line.values.len, 1));
        for (1..line.values.len) |index| {
            const from: [2]f32 = .{ (@as(f32, @floatFromInt(index - 1)) + 0.5) / count, scale.at(line.values[index - 1]) };
            const to: [2]f32 = .{ (@as(f32, @floatFromInt(index)) + 0.5) / count, scale.at(line.values[index]) };
            try ui.paint(.{ .segment = .{ .from = from, .to = to, .width = width, .color = line.color } });
        }
    }
    try footer(ui, theme, labels);
    try legend(ui, theme, series);
    try ui.close();
}

/// Opens the chart's column and makes its plot, which takes the paints that follow.
fn plot(ui: *Ui, theme: *const themes.Theme, key: uis.Key, options: Options) !void {
    const column: uis.Size = if (options.grow) .{ .grow = 1 } else .fit;
    _ = try ui.open(key, .{ .width = options.width, .height = column, .gap = ui.px(theme.space.small) });
    const height: uis.Size = if (options.grow) .{ .grow = 1 } else .{ .fixed = ui.px(options.height) };
    _ = try ui.leaf(.{ .name = "plot" }, .{ .width = .{ .grow = 1 }, .height = height });
}

fn axis(ui: *Ui, theme: *const themes.Theme, zero: f32) !void {
    try ui.paint(.{ .segment = .{ .from = .{ 0, zero }, .to = .{ 1, zero }, .width = @intCast(@max(ui.px(1), 1)), .color = theme.palette.border } });
}

fn footer(ui: *Ui, theme: *const themes.Theme, labels: []const []const u8) !void {
    _ = try ui.open(.{ .name = "labels" }, .{ .axis = .row, .width = .{ .grow = 1 } });
    for (labels, 0..) |text, index| {
        try texts.label(ui, theme, .{ .index = index }, text, .{ .kind = .caption, .width = .{ .grow = 1 }, .alignment = .center });
    }
    try ui.close();
}

fn legend(ui: *Ui, theme: *const themes.Theme, series: []const Series) !void {
    _ = try ui.open(.{ .name = "legend" }, .{ .axis = .row, .gap = ui.px(theme.space.large), .cross = .center });
    for (series, 0..) |line, index| {
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .gap = ui.px(theme.space.small), .cross = .center });
        const side: uis.Size = .{ .fixed = ui.px(10) };
        _ = try ui.leaf(.{ .name = "swatch" }, .{ .width = side, .height = side });
        try ui.paint(.{ .fill = .{ .color = line.color, .radius = 5 } });
        try texts.label(ui, theme, .{ .name = "name" }, line.name, .{ .kind = .caption });
        try ui.close();
    }
    try ui.close();
}
