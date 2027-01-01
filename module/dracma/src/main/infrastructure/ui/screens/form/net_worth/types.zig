//! The types of `screens/form/net_worth`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const ids = @import("domain/shared.zig").id;
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const net_worths = @import("infrastructure/ui/screens/form/net_worth/net_worth.zig");
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const grids = @import("infrastructure/ui/widgets.zig").grid;

/// The state of the screen: its reports, the groups closed in the table and the value whose memory is open.
pub const NetWorth = struct {
    /// Scrolled to the end at first: the last months and the change.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is in the panel; none shows the make-up of the assets.
    memory: ?Asked = null,
    listed: memories.Listed,
    /// The report of the year, and the value whose memory is open.
    report: reporteds.Reported,
    value: reporteds.Reported,
    /// The groups closed in the table.
    folding: grids.Folding,

    pub const init = net_worths.init;
    pub const deinit = net_worths.deinit;
    pub const build = net_worths.build;
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ids.Id, column: usize };
