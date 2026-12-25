// imports: 22
//! The screens of the app: what each shows in the top bar, its state and its frame. Without a book (no place on disk)
//! the screens of the ledger show why; with an empty one, the ones that only read it (Início, Parcelamentos, Evolução,
//! Patrimônio) show how to start.
const std = @import("std");

const messages = @import("domain/shared/messages.zig");
const charts = @import("infrastructure/ui/screens/chart.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
pub const Context = contexts.Context;
pub const Mirror = @import("infrastructure/ui/screens/facade/mirror.zig").Mirror;
const budgets = @import("infrastructure/ui/screens/form/budget.zig");
const conflicts = @import("infrastructure/ui/screens/form/conflicts.zig");
const evolutions = @import("infrastructure/ui/screens/form/evolution.zig");
const importings = @import("infrastructure/ui/screens/form/importing.zig");
const installments = @import("infrastructure/ui/screens/form/installments.zig");
const worths = @import("infrastructure/ui/screens/form/net_worth.zig");
const projects = @import("infrastructure/ui/screens/form/projects.zig");
const starts = @import("infrastructure/ui/screens/form/start.zig");
const statements = @import("infrastructure/ui/screens/form/statement.zig");
const waits = @import("infrastructure/ui/screens/wait.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const Screen = shells.Screen;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The tools of each screen, at the top of its content.
pub fn top(screen: Screen) shells.Top {
    return switch (screen) {
        .home, .ledger, .settings, .about, .gallery, .admin => .{ .period = .none, .search = false },
        .statement => .{ .action = messages.text("shell.action.statement") },
        .installments => .{},
        .budget, .evolution, .net_worth => .{ .period = .year },
        .chart => .{ .period = .none, .action = messages.text("shell.action.chart") },
        .projects => .{ .period = .none, .search = false, .action = messages.text("shell.action.projects") },
        .importing, .conflicts => .{ .period = .none },
    };
}

pub const Screens = struct {
    /// What the last try to load the example said.
    said: []const u8 = "",
    /// The example on its way to be kept.
    wait: waits.Wait = .{},
    /// Why there is no book, where there is none.
    missing: []const u8 = unopened,
    /// The screen whose opening was already timed (trace); the first frame of a screen is the one that opens it.
    opened: ?Screen = null,
    /// Counts the openings of screens: a report of the server is asked again at each.
    visit: u32 = 0,
    chart: charts.Chart,
    statement: statements.Statement,
    installments: installments.Installments,
    evolution: evolutions.Evolution,
    net_worth: worths.NetWorth,
    budget: budgets.Budget,
    projects: projects.Projects,
    importing: importings.Importing,
    conflicts: conflicts.Conflicts = .{},
    start: starts.Start,

    pub fn init(gpa: std.mem.Allocator) Screens {
        return .{
            .chart = .init(gpa),
            .statement = .init(gpa),
            .installments = .init(gpa),
            .evolution = .init(gpa),
            .net_worth = .init(gpa),
            .budget = .init(gpa),
            .projects = .init(gpa),
            .importing = .init(gpa),
            .start = .init(gpa),
        };
    }

    pub fn deinit(self: *Screens) void {
        self.chart.deinit();
        self.statement.deinit();
        self.installments.deinit();
        self.evolution.deinit();
        self.net_worth.deinit();
        self.budget.deinit();
        self.projects.deinit();
        self.importing.deinit();
        self.start.deinit();
    }

    /// Everything as new: nothing of the ledger that was open (what was chosen, typed, read or computed of it) stays.
    pub fn reset(self: *Screens, gpa: std.mem.Allocator) void {
        self.deinit();
        self.* = .init(gpa);
    }

    /// The content of `screen`, inside the shell.
    pub fn build(self: *Screens, ui: *Ui, theme: *const themes.Theme, screen: Screen, context: ?*Context) !void {
        const abouts = @import("infrastructure/ui/screens/form/about.zig");
        if (screen == .about) return abouts.build(ui, theme);
        const book = context orelse return missing(ui, theme, self.missing);
        if (self.wait.take(book)) |answer| {
            if (answer.refusal == null) book.book.say(loaded) else {
                self.said = failed;
                book.warn(self.said);
            }
        }
        if (self.opened != screen) self.visit +%= 1;
        book.visit = self.visit;
        if (screen == .chart) return self.chart.build(ui, theme, book);
        if (screen == .importing) return self.importing.build(ui, theme, book);
        if (screen == .conflicts) return self.conflicts.build(ui, theme, book);
        // Where something is written, an empty book is where it starts: its action, its cells.
        if (screen == .statement) return self.statement.build(ui, theme, book);
        if (screen == .projects) return self.projects.build(ui, theme, book);
        if (screen == .budget) return self.budget.build(ui, theme, book);
        if (book.book.ledger().transactions.all().len == 0) return self.empty(ui, theme, book);
        return switch (screen) {
            .home => self.start.build(ui, theme, book),
            .installments => self.installments.build(ui, theme, book),
            .evolution => self.evolution.build(ui, theme, book),
            // Patrimônio; the gallery and Configuração are built by the app.
            else => self.net_worth.build(ui, theme, book),
        };
    }

    /// What goes over the shell: dialogs and drawers.
    pub fn overlays(self: *Screens, ui: *Ui, theme: *const themes.Theme, screen: Screen, context: ?*Context) !void {
        const book = context orelse return;
        switch (screen) {
            .chart => try self.chart.overlays(ui, theme, book),
            .statement => try self.statement.overlays(ui, theme, book),
            .installments => try self.installments.overlays(ui, theme, book),
            .projects => try self.projects.overlays(ui, theme, book),
            .importing => try self.importing.overlays(ui, theme, book),
            .conflicts => try self.conflicts.overlays(ui, theme, book),
            else => {},
        }
    }

    /// When `screen` wants its next frame while something on it moves; null when nothing does.
    pub fn wake(self: *const Screens, screen: Screen, now: i64) ?i64 {
        return switch (screen) {
            .statement => self.statement.wake(now),
            .installments => self.installments.wake(now),
            else => null,
        };
    }

    fn empty(self: *Screens, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        try cards.begin(ui, theme, .{ .name = "empty" }, .{ .width = .fit });
        try texts.label(ui, theme, .{ .name = "title" }, messages.text("shell.empty.title"), .{ .kind = .title });
        const text = messages.text("shell.empty.text");
        try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });

        const buttons = @import("infrastructure/ui/widgets/button.zig");

        const samples = @import("infrastructure/ui/shell/sample.zig");
        if (try buttons.button(ui, theme, .{ .name = "sample" }, messages.text("shell.empty.load"), .{ .kind = .primary })) {
            self.said = if (samples.fill(context.book, context.scratch, context.today)) "" else |_| failed;
            if (self.said.len > 0) context.warn(self.said) else if (!self.wait.hold(context, null)) context.book.notice.set(loaded);
        }
        try cards.end(ui);
    }
};

const loaded = messages.text("shell.empty.loaded");
const failed = messages.text("shell.empty.failed");

/// The book of the device could not be opened.
pub const unopened = messages.text("shell.missing.unopened");
/// Another window of the device has it.
pub const in_use = messages.text("shell.missing.in_use");

fn missing(ui: *Ui, theme: *const themes.Theme, text: []const u8) !void {
    try cards.begin(ui, theme, .{ .name = "missing" }, .{ .width = .fit });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("shell.missing.title"), .{ .kind = .title });
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
}
