//! Manutenção, the other tab of Administração, after the approved prototype: Recalcular totalizadores, with a dialog that
//! confirms it, and the last recalculation, in a place that is always there. It is asked apart from the health, which
//! goes on being read; what it found comes with the health read right after it.
const std = @import("std");

const messages = @import("domain/shared.zig").messages;
const Here = @import("infrastructure/ui/screens/access/gate.zig").Here;
const Administration = @import("infrastructure/ui/screens/admin/admin.zig").Administration;
const requests = @import("infrastructure/ui/screens/admin/requests.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The tabs of the screen, as `Maintenance.tab` numbers them.
pub const tabs = [_][]const u8{ messages.text("admin.ui.tab.health"), messages.text("admin.ui.tab.maintenance") };

/// What the tab keeps between frames, and the recalculation on its way.
pub const Maintenance = struct {
    /// The tab shown; the screen opens on Saúde.
    tab: usize = 0,
    asking: requests.Asking,
    /// The dialog is open.
    confirming: bool = false,
    /// A recalculation ended: the health, which brings it, is read as soon as it can be.
    stale: bool = false,

    pub fn init(gpa: std.mem.Allocator) Maintenance {
        return .{ .asking = .init(gpa) };
    }

    pub fn deinit(self: *Maintenance) void {
        self.asking.deinit();
    }

    /// The session, or the mode, ended: what is on its way is no longer waited for.
    pub fn clear(self: *Maintenance) void {
        self.asking.drop();
        self.tab = 0;
        self.confirming = false;
        self.stale = false;
    }
};

pub fn build(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const waiting = self.maintenance.asking.waiting;
    const cards = @import("infrastructure/ui/widgets/card.zig");
    try cards.begin(ui, theme, .{ .name = "totals" }, .{});
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("admin.ui.totals.title"), .{ .kind = .strong });
    try texts.label(ui, theme, .{ .name = "text" }, messages.text("admin.ui.totals.text"), .{ .kind = .caption, .width = .{ .grow = 1 } });
    const name = if (waiting) messages.text("admin.ui.totals.running") else messages.text("admin.ui.totals.run");
    if (try buttons.button(ui, theme, .{ .name = "run" }, name, .{ .kind = .primary, .off = waiting })) self.maintenance.confirming = true;
    _ = try ui.open(.{ .name = "result" }, .{ .width = .{ .grow = 1 }, .gap = ui.px(8) });
    ui.shape().min[1] = ui.px(117);
    try result(self, here);
    try ui.close();
    try cards.end(ui);
}

/// The last recalculation, or that there was none.
fn result(self: *Administration, here: Here) !void {
    const ui = here.ui;
    const theme = here.theme;
    const report = self.report orelse return;
    const last = report.totals orelse
        return texts.label(ui, theme, .{ .name = "none" }, messages.text("admin.ui.totals.none"), .{ .kind = .muted });
    const lines = [_][2][]const u8{
        .{ messages.text("admin.ui.totals.last"), last.when },
        .{ messages.text("admin.ui.totals.ledgers"), last.ledgers },
        .{ messages.text("admin.ui.totals.fixed"), last.fixed },
        .{ messages.text("admin.ui.totals.duration"), last.duration },
    };
    for (lines, 0..) |line, index| {
        const most = .{ ui.px(420), std.math.maxInt(i32) };
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .max = most, .gap = ui.px(16) });
        try texts.label(ui, theme, .{ .name = "label" }, line[0], .{ .kind = .muted, .width = .{ .grow = 1 } });
        const color = if (index == 2 and last.wrong) theme.palette.warning else null;
        try texts.label(ui, theme, .{ .name = "value" }, line[1], .{ .kind = .strong, .color = color });
        try ui.close();
    }
    const said = if (last.wrong) messages.text("admin.ui.totals.wrong") else messages.text("admin.ui.totals.right");
    try texts.label(ui, theme, .{ .name = "said" }, said, .{ .kind = if (last.wrong) .body else .muted, .width = .{ .grow = 1 } });
}

/// Acts on the recalculation that ended, if one did.
pub fn settle(self: *Administration, here: Here) !void {
    const answer = self.maintenance.asking.take() orelse return;
    switch (answer.result.recount) {
        .done => |found| {
            self.maintenance.stale = true;
            switch (found.fixed) {
                0 => try here.told("admin.ui.totals.told.none", &.{}),
                1 => try here.told("admin.ui.totals.told.one", &.{}),
                else => |n| try here.told("admin.ui.totals.told.many", &.{.{ .name = "n", .value = .{ .number = n } }}),
            }
        },
        .refused => |why| {
            if (std.mem.eql(u8, why.key, "admin.sudo.required")) return self.over();
            if (!self.ended(why)) here.tell("{s}", .{try here.said(why)});
        },
    }
}

/// The dialog that confirms it.
pub fn overlay(self: *Administration, here: Here) !void {
    if (!self.maintenance.confirming) return;
    const ui = here.ui;
    const theme = here.theme;
    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    const closing = try dialogs.begin(ui, theme, .{ .name = "recount" }, messages.text("admin.ui.totals.run"), 460);
    const what = if (self.facade.every_ledger) messages.text("admin.ui.totals.confirm.every") else messages.text("admin.ui.totals.confirm.own");
    try texts.label(ui, theme, .{ .name = "first" }, what, .{ .kind = .muted, .width = .{ .grow = 1 } });
    const second = messages.text("admin.ui.totals.confirm.waits");
    try texts.label(ui, theme, .{ .name = "second" }, second, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try dialogs.foot(ui);
    try dialogs.actions(ui, theme);
    const cancel = try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{});
    const confirm = try buttons.button(ui, theme, .{ .name = "confirm" }, messages.text("admin.ui.totals.confirm"), .{ .kind = .primary });
    try ui.close();
    try dialogs.end(ui);
    if (closing or cancel or confirm) self.maintenance.confirming = false;
    if (confirm) try self.maintenance.asking.ask(self.lanes.write, self.facade, .{ .request = .recount });
}
