//! The functions of `screens/dialog/account_removal`; the types name the ones that are their methods.
const std = @import("std");

const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/dialog/account_removal/types.zig");
const Removal = types.Removal;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

pub fn init(gpa: std.mem.Allocator) Removal {
    return .{ .list = .init(gpa) };
}

pub fn deinit(self: *Removal) void {
    self.list.deinit();
}

pub fn ask(self: *Removal, id: Id) void {
    self.* = .{ .list = self.list, .account = id };
    self.list.reset();
}

pub fn build(self: *Removal, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
    const id = self.account orelse return;

    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;

    const messages = @import("domain/shared.zig").messages;
    if (try dialogs.begin(ui, theme, .{ .name = "removal" }, messages.text("chart.ui.removal"), 520)) self.account = null;
    const name = context.name(id);
    const question = try messages.fill(context.scratch, "chart.ui.removal.question", &.{.{ .name = "name", .value = .{ .text = name } }});

    const texts = @import("infrastructure/ui/widgets.zig").text;
    try texts.label(ui, theme, .{ .name = "question" }, question, .{ .width = .{ .grow = 1 } });

    const pickers = @import("infrastructure/ui/screens/account_list.zig");
    if (try pickers.list(ui, theme, .{ .name = "rebase" }, context, &self.list, self.rebase)) |chosen| self.rebase = chosen;
    try dialogs.foot(ui);
    try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
    try dialogs.actions(ui, theme);

    const buttons = @import("infrastructure/ui/widgets.zig").button;
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.account = null;
    const confirmed = try buttons.button(ui, theme, .{ .name = "delete" }, messages.text("ui.common.delete"), .{ .kind = .primary });
    try ui.close();
    try dialogs.end(ui);
    if (self.wait.take(context)) |answer| return answered(self, context, answer.refusal);
    if (confirmed) try delete(self, context, id);
}

fn delete(self: *Removal, context: *Context, id: Id) !void {
    const actions = @import("infrastructure/ui/shell.zig").actions;
    const answer = try actions.deleteAccount(context.book, context.scratch, .{ .account = id, .rebase = self.rebase });
    if (self.wait.hold(context, answer)) return;
    try answered(self, context, answer);
}

fn answered(self: *Removal, context: *Context, answer: anytype) !void {
    const refused = answer orelse {
        self.account = null;
        return;
    };
    self.said.set(try context.refusal(refused));
}
