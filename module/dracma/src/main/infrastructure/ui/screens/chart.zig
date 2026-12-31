//! Plano de contas: the tree of the five roots, each account with its type, and no balance (so it needs the accounts
//! alone, never the transactions); open and close the groups; the tools of a row are icons: a green "+" adds under it
//! (a root has only this one, an account of the last level does not have it), a pencil changes it, a padlock inactivates
//! or reactivates it, a red trash can deletes it. The rows come from the report of Plano de contas
//! (`form/reported.zig`): in the client mode the server computes them.
const std = @import("std");

const records = @import("application/usecases/records_use_case.zig");
const Row = records.Row;

const Id = @FieldType(Row, "id");
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const removals = @import("infrastructure/ui/screens/dialog/account_removal.zig");
const forms = @import("infrastructure/ui/screens/form/account_form.zig");
const reported = @import("infrastructure/ui/screens/form/reported.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const tables = @import("infrastructure/ui/widgets/table.zig");
const trees = @import("infrastructure/ui/widgets/tree.zig");

/// The columns of the table: the account, its type and, with no title, the tools of the row.
const columns = [_]tables.Column{
    .{ .title = messages.text("chart.ui.column.account") },
    .{ .title = messages.text("chart.ui.type"), .width = .{ .fixed = 130 } },
    .{ .title = "", .width = .{ .fixed = 140 } },
};

/// The screen: its dialogs, the groups closed and the report its rows come from.
pub const Chart = struct {
    /// The groups closed; the others show their accounts. The groups of the second level start closed.
    tree: trees.Tree(Id),
    gpa: std.mem.Allocator,
    form: forms.Form,
    removal: removals.Removal,
    said: contexts.Note = .{},
    report: reported.Reported,

    pub fn init(gpa: std.mem.Allocator) Chart {
        return .{ .gpa = gpa, .tree = .init(gpa), .form = .init(gpa), .removal = .init(gpa), .report = .init(gpa) };
    }

    pub fn deinit(self: *Chart) void {
        self.tree.deinit();
        self.form.deinit();
        self.removal.deinit();
        self.report.deinit();
    }

    /// Forgets which groups are closed: the next time the screen shows, the second level starts closed again.
    pub fn reset(self: *Chart) void {
        self.tree.reset();
    }

    pub fn build(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const found = try self.report.get(context, .{ .chart = context.today });
        self.tree.searching = context.search.len > 0;
        if (context.acted) try self.form.create(context, null);
        _ = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "tree" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        switch (found) {
            .ready => |report| try self.table(ui, theme, context, report.chart.rows),
            else => try reported.placeholder(ui, theme, found),
        }
        try ui.close();
        try ui.close();
    }

    pub fn overlays(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        _ = try self.form.build(ui, theme, context);
        try self.removal.build(ui, theme, context);
    }

    /// Closes, once, the groups right under the roots.
    fn seed(self: *Chart, context: *const Context, rows: []const Row) !void {
        if (self.tree.seeded) return;
        var groups: std.ArrayList(Id) = .empty;
        for (rows) |each| {
            if (each.depth == 1 and each.groups) try groups.append(context.scratch, each.id);
        }
        try self.tree.seed(groups.items);
    }

    fn table(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context, rows: []const Row) !void {
        try self.seed(context, rows);
        const shown = try self.visible(context, rows);
        const range = try tables.begin(ui, theme, .{ .name = "accounts" }, &columns, &self.tree.scroll, shown.len);
        for (shown[range.first..range.end], range.first..) |each, index| {
            const state = try tables.row(ui, theme, index, false);
            try self.row(ui, theme, context, each);
            try tables.endRow(ui);
            try self.tree.rowClicked(state, each.id, each.groups);
        }
        try tables.end(ui);
    }

    /// The rows, in the tree's order, whose groups are all open. Searching: the matches show even under closed groups,
    /// and so do the groups they are in.
    fn visible(self: *const Chart, context: *const Context, rows: []const Row) ![]const Row {
        if (context.search.len > 0) return matching(context, rows);
        var result: std.ArrayList(Row) = .empty;
        var closed: u32 = std.math.maxInt(u32);
        for (rows) |each| {
            if (each.depth > closed) continue;
            closed = if (self.tree.isClosed(each.id)) each.depth else std.math.maxInt(u32);
            try result.append(context.scratch, each);
        }
        return result.items;
    }

    /// The rows that have the search, and their groups: from the last row up, a group is wanted when a match comes
    /// under it.
    fn matching(context: *const Context, rows: []const Row) ![]const Row {
        var result: std.ArrayList(Row) = .empty;
        var below: u32 = 0;
        var index = rows.len;
        while (index > 0) {
            index -= 1;
            const each = rows[index];
            if (each.depth >= below and !context.matches(each.name)) continue;
            below = each.depth;
            try result.append(context.scratch, each);
        }
        std.mem.reverse(Row, result.items);
        return result.items;
    }

    fn row(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context, shown: Row) !void {
        try self.nameCell(ui, theme, shown);

        const names = @import("infrastructure/ui/screens/names.zig");
        try tables.cell(ui, theme, &columns, 1, if (shown.root) "" else names.types.get(shown.type));
        const gap = ui.px(theme.space.small);
        _ = try ui.open(.{ .index = 2 }, .{ .axis = .row, .width = columns[2].size(ui), .justify = .end, .cross = .center, .gap = gap });
        try self.tools(context, ui, theme, shown);
        try ui.close();
    }

    fn nameCell(self: *Chart, ui: *Ui, theme: *const themes.Theme, shown: Row) !void {
        const depth: i32 = shown.depth;
        const padding: uis.Insets = .{ .left = ui.px(depth * 20) };
        _ = try ui.open(.{ .index = 0 }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(6) });
        if (shown.groups and !self.tree.searching) try self.tree.toggle(ui, theme, shown.id) else try trees.Tree(Id).spacer(ui);

        const texts = @import("infrastructure/ui/widgets/text.zig");
        const kind_: texts.Kind = if (shown.root) .strong else .body;
        const color = if (shown.inactive) theme.palette.muted else null;
        try texts.label(ui, theme, .{ .name = "name" }, shown.name, .{ .kind = kind_, .color = color, .yields = true });

        const badges = @import("infrastructure/ui/widgets/badge.zig");
        if (shown.inactive) try badges.badge(ui, theme, .{ .name = "inactive" }, messages.text("chart.ui.inactive"), .neutral);
        try ui.close();
    }

    // parameters: 5
    fn tools(self: *Chart, context: *Context, ui: *Ui, theme: *const themes.Theme, shown: Row) !void {
        const icons = @import("infrastructure/ui/widgets/icon.zig");
        if (shown.room) {
            if (try icons.button(ui, theme, .{ .name = "add" }, .add)) try self.form.create(context, shown.id);
        }
        if (shown.root) return;
        if (try icons.button(ui, theme, .{ .name = "edit" }, .edit)) try self.form.change(context, shown.id);
        const padlock: icons.Icon = if (shown.inactive) .unlock else .lock;
        if (try icons.button(ui, theme, .{ .name = "freeze" }, padlock)) try self.freeze(context, shown.id, !shown.inactive);
        if (try icons.button(ui, theme, .{ .name = "delete" }, .delete)) self.removal.ask(shown.id);
    }

    pub fn freeze(self: *Chart, context: *Context, id: Id, inactive: bool) !void {
        const actions = @import("infrastructure/ui/shell/actions.zig");
        const refused = try actions.freezeAccount(context.book, context.scratch, id, inactive);
        self.said.len = 0;
        if (refused) |found| {
            self.said.set(try context.refusal(found));
            context.warn(self.said.text());
        }
    }
};
