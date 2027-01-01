// imports: 13
//! The types of `screens/screens`. The functions are in `screens.zig`; a type names the ones that are its methods.
const messages = @import("domain/shared.zig").messages;
const conflicts = @import("infrastructure/ui/screens/form/conflicts.zig");
const installments = @import("infrastructure/ui/screens/form/installments.zig");
const projects = @import("infrastructure/ui/screens/form/projects.zig");
const screens = @import("infrastructure/ui/screens/screens/screens.zig");
const shells = @import("infrastructure/ui/shell.zig");
const Screen = shells.Screen;

/// The state of every screen of the ledger, kept while the app moves between them. Configuração is kept by the app.
pub const Screens = struct {
    /// Why there is no book, where there is none.
    missing: []const u8 = unopened,
    /// The screen whose opening was already timed (trace); the first frame of a screen is the one that opens it.
    opened: ?Screen = null,
    /// Counts the openings of screens: a report of the server is asked again at each.
    visit: u32 = 0,
    chart: @import("infrastructure/ui/screens/chart.zig").Chart,
    statement: @import("infrastructure/ui/screens/form/statement.zig").Statement,
    installments: installments.Installments,
    evolution: @import("infrastructure/ui/screens/form/evolution.zig").Evolution,
    net_worth: @import("infrastructure/ui/screens/form/net_worth.zig").NetWorth,
    budget: @import("infrastructure/ui/screens/form/budget.zig").Budget,
    projects: projects.Projects,
    importing: @import("infrastructure/ui/screens/form/importing.zig").Importing,
    conflicts: conflicts.Conflicts = .{},
    start: @import("infrastructure/ui/screens/form/start.zig").Start,

    pub const init = screens.init;
    pub const leave = screens.leave;
    pub const deinit = screens.deinit;
    pub const reset = screens.reset;
    pub const build = screens.build;
    pub const overlays = screens.overlays;
    pub const wake = screens.wake;
};

/// The book of the device could not be opened.
pub const unopened = messages.text("shell.missing.unopened");
