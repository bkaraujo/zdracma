//! The types of `screens/form/evolution`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const ids = @import("domain/shared.zig").id;
const evolutions = @import("infrastructure/ui/screens/form/evolution/evolution.zig");
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const grids = @import("infrastructure/ui/widgets.zig").grid;

/// The screen between frames: the table, its scroll and the panel of detail.
pub const Evolution = struct {
    /// Scrolled to the end at first: the last months, the total and the average.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is open.
    memory: ?Asked = null,
    listed: memories.Listed,
    /// The report of the year, and the value whose memory is open.
    report: reporteds.Reported,
    value: reporteds.Reported,
    /// The groups closed in the table.
    folding: grids.Folding,

    pub const init = evolutions.init;
    pub const deinit = evolutions.deinit;
    pub const build = evolutions.build;
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ?ids.Id, column: usize };
