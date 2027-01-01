//! The types of `widgets/chart`. The functions are in `chart.zig`; a type names the ones that are its methods.
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const chart = @import("infrastructure/ui/widgets/chart/chart.zig");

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

    pub const of = chart.of;
    pub const fitted = chart.fitted;
    pub const at = chart.at;
};
