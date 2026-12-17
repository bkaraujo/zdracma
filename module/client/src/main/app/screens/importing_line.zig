// imports: 13
//! The dialog of a line of the document still to be imported: whether it goes, and into which category, among the
//! accounts of income and expense without subaccounts that are not frozen.
const std = @import("std");

const pickers = @import("app/screens/account_list.zig");
const contexts = @import("app/screens/context.zig");
const Context = contexts.Context;
const reviewing = @import("app/screens/importing_review.zig");
const ids = @import("domain/id.zig");
const Id = ids.Id;
const reviews = @import("domain/importing/review.zig");
const themes = @import("ui/theme.zig");
const Theme = themes.Theme;
const uis = @import("ui/ui.zig");
const Ui = uis.Ui;
const lists = @import("ui/widgets/list.zig");
const tables = @import("ui/widgets/table.zig");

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

        const dialogs = @import("ui/widgets/dialog.zig");
        if (try dialogs.begin(ui, theme, .{ .name = "line" }, "Linha do documento", 560)) self.editing = null;
        const parsed = editing.line.parsed;

        const texts = @import("ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "name" }, parsed.name, .{ .kind = .strong, .width = .{ .grow = 1 } });
        const values = .{ try contexts.day(context.scratch, parsed.date), try context.amount(parsed.amount) };
        const text = try std.fmt.allocPrint(context.scratch, "{s} · {s}", values);
        try texts.label(ui, theme, .{ .name = "what" }, text, .{ .kind = .caption, .width = .{ .grow = 1 } });

        const buttons = @import("ui/widgets/button.zig");
        _ = try buttons.checkbox(ui, theme, .{ .name = "include" }, &choice.include, "Importar esta linha");
        try texts.label(ui, theme, .{ .name = "category_label" }, "Categoria", .{ .kind = .tag });
        try self.categories(ui, theme, context, &choice.category);
        try dialogs.actions(ui, theme);
        if (try buttons.button(ui, theme, .{ .name = "done" }, "Pronto", .{ .kind = .primary })) self.editing = null;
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

    const kinds = @import("domain/accounting/kind.zig");
    for (try chart.rootIds(context.scratch)) |root| {
        if (!kinds.flags(chart.get(root).type).evolution) continue;
        for ((try chart.subtree(context.scratch, root))[1..]) |id| {
            if (!chart.hasChildren(id) and !chart.frozen(id)) try result.append(context.scratch, id);
        }
    }
    return result.items;
}
