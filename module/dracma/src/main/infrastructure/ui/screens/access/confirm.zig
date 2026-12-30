//! The dialog of Livro e membros: taking a member out, leaving the ledger, or removing it (its name typed again).
//! Cancelar, Escape or a click outside closes it; the confirming button does what it says, and leaving or removing goes
//! back to Escolher livro.
const std = @import("std");

const Refusal = @import("domain/shared/refusal.zig").Refusal;
const gates = @import("infrastructure/ui/screens/access/gate.zig");
const Gate = gates.Gate;
const Here = gates.Here;
const members = @import("infrastructure/ui/screens/access/members.zig");

/// What the dialog says: its title, two lines and its button.
const Words = struct { title: []const u8, first: []const u8, second: []const u8, button: []const u8 };

pub fn build(gate: *Gate, here: Here) !void {
    const self = &gate.membership;
    const confirm = self.confirm orelse return;
    const opened = if (gate.ledger) |*found| found else return;
    const ledger = opened.name.text();
    const scratch = here.scratch;

    const messages = @import("domain/shared/messages.zig");
    const words: Words = switch (confirm) {
        .remove => |member| .{
            .title = try messages.fill(scratch, "members.remove.title", &.{.{ .name = "name", .value = .{ .text = member.name.text() } }}),
            .first = try messages.fill(scratch, "members.remove.first", &.{
                .{ .name = "name", .value = .{ .text = member.name.text() } },
                .{ .name = "ledger", .value = .{ .text = ledger } },
            }),
            .second = messages.text("members.remove.second"),
            .button = messages.text("members.remove"),
        },
        .leave => .{
            .title = try messages.fill(scratch, "members.leave.title", &.{.{ .name = "ledger", .value = .{ .text = ledger } }}),
            .first = messages.text("members.leave.first"),
            .second = messages.text("members.leave.second"),
            .button = messages.text("members.leave"),
        },
        .delete => .{
            .title = try messages.fill(scratch, "members.delete.title", &.{.{ .name = "ledger", .value = .{ .text = ledger } }}),
            .first = messages.text("members.delete.first"),
            .second = messages.text("members.delete.second"),
            .button = messages.text("members.delete"),
        },
    };
    const ui = here.ui;
    const theme = here.theme;

    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    const closing = try dialogs.begin(ui, theme, .{ .name = "confirm" }, words.title, 560);

    const texts = @import("infrastructure/ui/widgets/text.zig");
    try texts.label(ui, theme, .{ .name = "first" }, words.first, .{ .width = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "second" }, words.second, .{ .kind = .muted, .width = .{ .grow = 1 } });
    var typed = false;

    const entry = @import("infrastructure/ui/screens/access/entry.zig");
    const asked: entry.Labeled = .{ .name = "typed", .caption = messages.text("members.delete.typed") };
    if (confirm == .delete) {
        const written = try entry.labeled(here, &self.typed, asked);
        if (written.changed) self.said_confirm = .{};
        typed = written.submitted;
    }
    try dialogs.foot(ui);
    try dialogs.said(ui, theme, self.said_confirm.text());
    try dialogs.actions(ui, theme);

    const buttons = @import("infrastructure/ui/widgets/button.zig");
    const cancel = try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{});
    const done = try buttons.button(ui, theme, .{ .name = "confirm" }, words.button, .{ .kind = .danger });
    try ui.close();
    try dialogs.end(ui);
    if (closing or cancel) return dismiss(gate);
    if (done or typed) try act(gate, opened.*, here, confirm);
}

fn dismiss(gate: *Gate) void {
    gate.membership.confirm = null;
    gate.membership.said_confirm = .{};
}

fn act(gate: *Gate, ledger: gates.Opened, here: Here, confirm: members.Confirm) !void {
    const self = &gate.membership;
    switch (confirm) {
        .remove => |member| try gate.ask(here, .{ .remove_member = .{ .ledger = ledger.id, .user = member.user } }),
        .leave => |me| try gate.ask(here, .{ .leave_ledger = .{ .ledger = ledger.id, .user = me } }),
        .delete => try gate.ask(here, .{ .remove_ledger = .{ .ledger = ledger.id, .name = ledger.name.text(), .typed = self.typed.slice() } }),
    }
}

/// What taking a member out answered.
pub fn removed(gate: *Gate, here: Here, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.membership.said_confirm, found);
    try here.told("members.removed", &.{});
    gate.lists.stale = true;
    dismiss(gate);
}

/// What leaving the ledger answered.
pub fn left(gate: *Gate, here: Here, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.membership.said_confirm, found);
    try here.told("members.left", &.{});
    dismiss(gate);
    gate.choose();
}

/// What removing the ledger answered.
pub fn deleted(gate: *Gate, here: Here, why: ?Refusal) !void {
    if (why) |found| return gate.refuse(here, &gate.membership.said_confirm, found);
    try here.told("members.deleted", &.{});
    dismiss(gate);
    gate.choose();
}
