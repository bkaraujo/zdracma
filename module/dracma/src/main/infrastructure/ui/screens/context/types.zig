//! The types of `screens/context`. The functions are in `context.zig`; a type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const i18n = @import("commons/i18n.zig");
const date = @import("commons/time.zig").date;
const context = @import("infrastructure/ui/screens/context/context.zig");
const books = @import("infrastructure/ui/shell.zig").book;
const toasts = @import("infrastructure/ui/widgets.zig").toast;

/// Made anew for each frame, so a screen keeps nothing of it; `scratch` lasts the frame.
pub const Context = struct {
    book: *books.Book,
    scratch: Allocator,
    period: date.YearMonth,
    today: date.Date,
    /// The time of the frame, in milliseconds of the platform's clock (what moves: a drawer coming in).
    now: i64 = 0,
    /// The top bar's action was pressed on this frame.
    acted: bool = false,
    /// Whether the times of this frame are worth a log: the user acted, or the screen is opening. The other frames (a
    /// move of the pointer) would flood it.
    timed: bool = false,
    search: []const u8 = "",
    /// Considerar planejados, and the tool of the screen pressed on this frame.
    planned: bool = true,
    tool: ?@import("infrastructure/ui/shell.zig").Tool = null,
    /// Where Exportar saves; none where there is no folder of downloads.
    downloads: ?@import("infrastructure/persistence.zig").export_file.Folder = null,
    /// Where the reports come from in the client mode; none in the others, which compute them.
    reports: ?@import("infrastructure/ui/screens/form/reported.zig").Source = null,
    /// Which opening of a screen this is: a report of the server is asked again each time.
    visit: u32 = 0,
    /// The messages of the refusals; without them a refusal shows its key.
    catalog: ?i18n.Catalog = null,
    /// The notices over the window: a refusal outside a form shows there, so the screen keeps its layout.
    notices: ?*toasts.Toasts = null,

    pub const chart = context.chart;
    pub const ledger = context.ledger;
    pub const name = context.name;
    pub const depth = context.depth;
    pub const amount = context.amount;
    pub const refusal = context.refusal;
    pub const warn = context.warn;
    pub const matches = context.matches;
};
