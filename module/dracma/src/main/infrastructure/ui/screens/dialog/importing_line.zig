// imports: 14
//! The dialog of a line of the document still to be imported: whether it goes, and into which category, among the
//! accounts of income and expense without subaccounts that are not frozen.
const std = @import("std");

const reviews = @import("domain/importing/review.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const pickers = @import("infrastructure/ui/screens/account_list.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const reviewing = @import("infrastructure/ui/screens/form/importing_review.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const Theme = themes.Theme;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");

pub const LineDialog = struct {
    editing: ?reviewing.Line = null,
    list: pickers.List,

    pub fn init(gpa: std.mem.Allocator) LineDialog {
        return .{ .list = .init(gpa) };
    }

    pub fn deinit(self: *LineDialog) void {
        self.list.deinit();
    }

    pub fn open(self: *LineDialog, line: reviewing.Line) void {
        self.editing = line;
        self.list.reset();
    }

    pub fn build(self: *LineDialog, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const editing = self.editing orelse return;
        const choice = editing.choice;

        const dialogs = @import("infrastructure/ui/widgets/dialog.zig");

        const messages = @import("domain/shared/messages.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "line" }, messages.text("importing.ui.line"), 560)) self.editing = null;
        const parsed = editing.line.parsed;

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "name" }, parsed.name, .{ .kind = .strong, .width = .{ .grow = 1 } });
        const values = .{ try contexts.day(context.scratch, parsed.date), try context.amount(parsed.amount) };
        const text = try std.fmt.allocPrint(context.scratch, "{s} · {s}", values);
        try texts.label(ui, theme, .{ .name = "what" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });

        const buttons = @import("infrastructure/ui/widgets/button.zig");
        _ = try buttons.checkbox(ui, theme, .{ .name = "include" }, &choice.include, messages.text("importing.ui.line.include"));
        try texts.label(ui, theme, .{ .name = "category_label" }, messages.text("importing.ui.category"), .{ .kind = .tag });
        try self.categories(ui, theme, context, &choice.category);
        try dialogs.foot(ui);
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "done" }, messages.text("importing.ui.line.done"), .{ .kind = .primary })) self.editing = null;
        try ui.close();
        try dialogs.end(ui);
    }

    fn categories(self: *LineDialog, ui: *Ui, theme: *const Theme, context: *Context, category: *?Id) !void {
        const offer: pickers.Offer = .{ .all = try leaves(context), .chosen = category.*, .height = 220 };
        if (try pickers.pick(ui, theme, .{ .name = "accounts" }, context, &self.list, offer)) |picked| category.* = picked;
    }
};

/// The accounts of income and expense without subaccounts that are not frozen, in the order of the chart.
fn leaves(context: *Context) ![]const Id {
    const chart = context.chart();
    var result: std.ArrayList(Id) = .empty;

    const kinds = @import("domain/ledger/kind.zig");
    for (try chart.rootIds(context.scratch)) |root| {
        if (!kinds.flags(chart.get(root).type).evolution) continue;
        for ((try chart.subtree(context.scratch, root))[1..]) |id| {
            if (!chart.hasChildren(id) and !chart.frozen(id)) try result.append(context.scratch, id);
        }
    }
    return result.items;
}
