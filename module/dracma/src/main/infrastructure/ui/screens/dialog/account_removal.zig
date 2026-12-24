//! The dialog that deletes an account: an account with entries asks where they go.
const std = @import("std");

const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const pickers = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const waits = @import("infrastructure/ui/screens/wait.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

pub const Removal = struct {
    account: ?Id = null,
    /// Where its entries go.
    rebase: ?Id = null,
    list: pickers.List,
    wait: waits.Wait = .{},
    said: contexts.Note = .{},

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

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "removal" }, "Excluir conta", 520)) self.account = null;
        const asked = "Excluir \"{s}\"? Se ela tiver lançamentos, escolha para onde vão.";
        const question = try std.fmt.allocPrint(context.scratch, asked, .{context.name(id)});

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "question" }, question, .{ .width = .{ .grow = 1 } });
        if (try pickers.list(ui, theme, .{ .name = "rebase" }, context, &self.list, self.rebase)) |chosen| self.rebase = chosen;
        try dialogs.foot(ui);
        try dialogs.said(ui, theme, self.said.text());
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{})) self.account = null;
        const confirmed = try buttons.button(ui, theme, .{ .name = "delete" }, "Excluir", .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (self.wait.take(context)) |answer| return self.answered(context, answer.refusal);
        if (confirmed) try self.delete(context, id);
    }

    fn delete(self: *Removal, context: *Context, id: Id) !void {
        const actions = @import("infrastructure/ui/shell/actions.zig");
        const answer = if (context.facade()) |mirror|
            try mirror.remove(context.scratch, id)
        else
            try actions.deleteAccount(context.book, context.scratch, .{ .account = id, .rebase = self.rebase });
        if (self.wait.hold(context, answer)) return;
        try self.answered(context, answer);
    }

    fn answered(self: *Removal, context: *Context, answer: anytype) !void {
        const refused = answer orelse {
            self.account = null;
            return;
        };
        self.said.set(try context.refusal(refused));
    }
};
