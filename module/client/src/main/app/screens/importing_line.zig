// imports: 13
//! The dialog of a line of the document still to be imported: whether it goes, and into which category, among the
//! accounts of income and expense without subaccounts that are not frozen.
const std = @import("std");
const ids = @import("domain/id.zig");
const kinds = @import("domain/accounting/kind.zig");
const reviews = @import("domain/importing/review.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const buttons = @import("ui/widgets/button.zig");
const dialogs = @import("ui/widgets/dialog.zig");
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");
const pickers = @import("app/screens/account_list.zig");
const contexts = @import("app/screens/context.zig");
const reviewing = @import("app/screens/importing_review.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Id = ids.Id;
const Theme = themes.Theme;

pub const LineDialog = struct {
    editing: ?reviewing.Line = null,
    scroll: lists.Scroll = .{},

    pub fn open(self: *LineDialog, line: reviewing.Line) void {
        self.* = .{ .editing = line };
    }

    pub fn build(self: *LineDialog, ui: *Ui, theme: *const Theme, context: *Context) !void {
        const editing = self.editing orelse return;
        const choice = editing.choice;
        if (try dialogs.begin(ui, theme, .{ .name = "line" }, "Linha do documento", 560)) self.editing = null;
        const parsed = editing.line.parsed;
        try texts.label(ui, theme, .{ .name = "name" }, parsed.name, .{ .kind = .strong, .width = .{ .grow = 1 } });
        const values = .{ try contexts.day(context.scratch, parsed.date), try context.amount(parsed.amount) };
        const text = try std.fmt.allocPrint(context.scratch, "{s} · {s}", values);
        try texts.label(ui, theme, .{ .name = "what" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });
        _ = try buttons.checkbox(ui, theme, .{ .name = "include" }, &choice.include, "Importar esta linha");
        try texts.label(ui, theme, .{ .name = "category_label" }, "Categoria", .{ .kind = .tag });
        try self.categories(ui, theme, context, &choice.category);
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "done" }, "Pronto", .{ .kind = .primary })) self.editing = null;
        try ui.close();
        try dialogs.end(ui);
    }

    fn categories(self: *LineDialog, ui: *Ui, theme: *const Theme, context: *Context, category: *?Id) !void {
        const found = try leaves(context);
        const rows: lists.Rows = .{ .count = found.len, .height = ui.px(theme.row) };
        const range = try lists.begin(ui, theme, .{ .name = "accounts" }, &self.scroll, rows, .{ .height = .{ .fixed = ui.px(220) } });
        for (found[range.first..range.end], range.first..) |id, index| {
            const picked = if (category.*) |current| ids.eql(current, id) else false;
            if ((try tables.row(ui, theme, index, picked)).clicked) category.* = id;
            try texts.label(ui, theme, .{ .name = "name" }, try pickers.indented(context, id), .{ .width = .{ .grow = 1 } });
            try tables.endRow(ui);
        }
        try lists.end(ui);
    }
};

/// The accounts of income and expense without subaccounts that are not frozen, in the order of the chart.
fn leaves(context: *Context) ![]const Id {
    const chart = context.chart();
    var result: std.ArrayList(Id) = .empty;
    for (try chart.rootIds(context.scratch)) |root| {
        if (!kinds.flags(chart.get(root).type).evolution) continue;
        for ((try chart.subtree(context.scratch, root))[1..]) |id| {
            if (!chart.hasChildren(id) and !chart.frozen(id)) try result.append(context.scratch, id);
        }
    }
    return result.items;
}
