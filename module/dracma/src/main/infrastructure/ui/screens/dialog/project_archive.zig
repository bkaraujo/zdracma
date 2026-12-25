//! The dialog over Projetos that asks before a project is archived: it leaves the main list and is read only, and it
//! says the balance the project ends with.
const std = @import("std");

const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const Theme = @import("infrastructure/ui/toolkit/theme.zig").Theme;
const Ui = @import("infrastructure/ui/toolkit/ui.zig").Ui;

pub const Archive = struct {
    /// The project whose Arquivar was pressed: the dialog asks first.
    confirming: ?Id = null,

    /// The project to archive, once Arquivar was confirmed.
    pub fn build(self: *Archive, ui: *Ui, theme: *const Theme, context: *const Context) !?Id {
        const id = self.confirming orelse return null;
        const project = context.book.ledger().projects.projects.get(id) orelse {
            self.confirming = null;
            return null;
        };

        const messages = @import("domain/shared/messages.zig");
        const title = try messages.fill(context.scratch, "projects.ui.archive.title", &.{.{ .name = "name", .value = .{ .text = project.name } }});

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "archive" }, title, 480)) self.confirming = null;

        const reports = @import("domain/projects/report.zig");
        const views = @import("infrastructure/ui/screens/form/project_view.zig");
        const figures = views.summary(try reports.report(context.book.ledger(), context.scratch, id));
        const left = try context.amount(figures.expected.minus(figures.spent));
        const first = messages.text("projects.ui.archive.first");

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "text" }, first, .{ .kind = .muted, .width = .{ .grow = 1 } });
        const second = try messages.fill(context.scratch, "projects.ui.archive.second", &.{.{ .name = "balance", .value = .{ .text = left } }});
        try texts.label(ui, theme, .{ .name = "left" }, second, .{ .kind = .muted, .width = .{ .grow = 1 } });
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.confirming = null;
        const pressed = try buttons.button(ui, theme, .{ .name = "save" }, messages.text("projects.ui.archive"), .{ .kind = .primary });
        try ui.close();
        try dialogs.end(ui);
        if (!pressed) return null;
        self.confirming = null;
        return id;
    }
};
