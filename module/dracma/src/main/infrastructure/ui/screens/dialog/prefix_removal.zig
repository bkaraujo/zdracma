//! The dialog that deletes a prefix of the import: what was imported with it stays as it is.
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;

/// The dialog between frames: open while `prefix`, the one to delete, is not null.
pub const Removal = struct {
    prefix: ?Id = null,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

    pub fn ask(self: *Removal, id: Id) void {
        self.* = .{ .prefix = id };
    }

    pub fn build(self: *Removal, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const id = self.prefix orelse return;
        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        const messages = @import("domain/shared.zig").messages;
        if (try dialogs.begin(ui, theme, .{ .name = "prefix_removal" }, messages.text("importing.ui.prefix.removal"), 480)) self.prefix = null;
        const name = if (context.ledger().rules.map.get(id)) |rule| rule.prefix else "";
        const key = "importing.ui.prefix.removal.question";
        const asked = try messages.fill(context.scratch, key, &.{.{ .name = "prefix", .value = .{ .text = name } }});

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "question" }, asked, .{ .width = .{ .grow = 1 } });
        const then = messages.text("importing.ui.prefix.removal.then");
        try texts.label(ui, theme, .{ .name = "then" }, then, .{ .width = .{ .grow = 1 } });
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.shown(ui.input.edits));
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.prefix = null;
        const confirmed = try buttons.button(ui, theme, .{ .name = "delete" }, messages.text("ui.common.delete"), .{ .kind = .danger });
        try ui.close();
        try dialogs.end(ui);
        if (self.wait.take(context)) |answer| return self.answered(context, answer.refusal);
        if (confirmed) try self.delete(context, id);
    }

    fn delete(self: *Removal, context: *Context, id: Id) !void {
        const actions = @import("infrastructure/ui/shell/actions.zig");
        const refused = try actions.deleteRule(context.book, context.scratch, id);
        if (self.wait.hold(context, refused)) return;
        try self.answered(context, refused);
    }

    fn answered(self: *Removal, context: *Context, refused: ?Refusal) !void {
        if (refused) |found| return self.said.set(try context.refusal(found));
        self.prefix = null;
    }
};
