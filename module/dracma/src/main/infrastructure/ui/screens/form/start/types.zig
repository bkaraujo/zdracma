//! The types of `screens/form/start`. The functions are in `start.zig`; a type names the ones that are its methods.
const money = @import("domain/shared.zig").money;
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const start = @import("infrastructure/ui/screens/form/start/start.zig");

/// The tab chosen: Geral, Entradas or Saídas, in the order of `kinds`.
pub const Kind = enum { all, incoming, outgoing };

/// The period chosen, in the order of `spans` and `lengths`.
pub const Span = enum { month, quarter, half, year };

/// The state of the screen: the tab, the period, whether the eye hides the values, and the report.
pub const Start = struct {
    kind: Kind = .all,
    span: Span = .half,
    hidden: bool = false,
    reported: reporteds.Reported,

    /// A line of the legend: `name` is its key and picks its color, `text` is what it shows.
    pub const Dot = struct { name: []const u8, text: []const u8, value: money.Money };

    pub const init = start.init;
    pub const deinit = start.deinit;
    pub const build = start.build;
};
