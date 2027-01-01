//! Charts drawn with fills and straight lines: bars (one value per label, below the axis when negative) and lines (one
//! or more series over the same labels). The bars' scale holds zero, the lines' fits their values; the labels go under
//! the plot.
//!
//! The interface of `widgets/chart/`, read as `widgets.chart`.
const chart = @import("infrastructure/ui/widgets/chart/chart.zig");
pub const bars = chart.bars;
pub const grouped = chart.grouped;
pub const lines = chart.lines;
pub const stacked = chart.stacked;
const types = @import("infrastructure/ui/widgets/chart/types.zig");
pub const Options = types.Options;
pub const Scale = types.Scale;
pub const Series = types.Series;
