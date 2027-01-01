//! The functions of `screens/screens`; the types name the ones that are their methods.
const std = @import("std");

const messages = @import("domain/shared.zig").messages;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const types = @import("infrastructure/ui/screens/screens/types.zig");
const Screens = types.Screens;
const shells = @import("infrastructure/ui/shell.zig");
const Screen = shells.Screen;
const Ui = @import("infrastructure/ui/toolkit.zig").ui.Ui;
const themes = @import("infrastructure/ui/toolkit.zig").theme;

/// The tools of each screen, at the top of its content.
pub fn top(screen: Screen) shells.Top {
    return switch (screen) {
        .home, .ledger, .settings, .admin => .{ .period = .none, .search = false },
        .statement => .{ .action = messages.text("shell.action.statement") },
        .installments => .{},
        .budget => .{ .period = .year, .tools = .budget },
        .evolution => .{ .period = .year, .tools = .evolution },
        .net_worth => .{ .period = .year },
        .chart => .{ .period = .none, .action = messages.text("shell.action.chart") },
        .projects => .{ .period = .none, .search = false, .action = messages.text("shell.action.projects") },
        .importing, .conflicts => .{ .period = .none },
    };
}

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

/// Leaving a screen with a tree of accounts forgets its open groups: it opens again with the second level closed.
pub fn leave(self: *Screens, shown: Screen) void {
    if (shown != .chart) self.chart.reset();
    if (shown != .budget) self.budget.folding.reset();
    if (shown != .evolution) self.evolution.folding.reset();
    if (shown != .net_worth) self.net_worth.folding.reset();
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
    const book = context orelse return missing(ui, theme, self.missing);
    if (self.opened != screen) self.visit +%= 1;
    book.visit = self.visit;
    if (screen == .chart) return self.chart.build(ui, theme, book);
    if (screen == .importing) return self.importing.build(ui, theme, book);
    if (screen == .conflicts) return self.conflicts.build(ui, theme, book);
    if (screen == .statement) return self.statement.build(ui, theme, book);
    if (screen == .projects) return self.projects.build(ui, theme, book);
    if (screen == .budget) return self.budget.build(ui, theme, book);
    return switch (screen) {
        .home => self.start.build(ui, theme, book),
        .installments => self.installments.build(ui, theme, book),
        .evolution => self.evolution.build(ui, theme, book),
        // Patrimônio; Configuração is built by the app.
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
        .evolution => try self.evolution.listed.overlays(ui, theme, book),
        .net_worth => try self.net_worth.listed.overlays(ui, theme, book),
        .projects => try self.projects.overlays(ui, theme, book),
        .importing => try self.importing.overlays(ui, theme, book),
        .conflicts => try self.conflicts.overlays(ui, theme, book),
        .budget => try self.budget.overlays(ui, theme, book),
        else => {},
    }
}

/// When `screen` wants its next frame while something on it moves; null when nothing does.
pub fn wake(self: *const Screens, screen: Screen, now: i64) ?i64 {
    return switch (screen) {
        .statement => self.statement.wake(now),
        .installments => self.installments.wake(now),
        .evolution => self.evolution.listed.wake(now),
        .net_worth => self.net_worth.listed.wake(now),
        else => null,
    };
}

/// Another window of the device has it.
pub const in_use = messages.text("shell.missing.in_use");

fn missing(ui: *Ui, theme: *const themes.Theme, text: []const u8) !void {
    const cards = @import("infrastructure/ui/widgets.zig").card;
    try cards.begin(ui, theme, .{ .name = "missing" }, .{ .width = .fit });

    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("shell.missing.title"), .{ .kind = .title });
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
}
