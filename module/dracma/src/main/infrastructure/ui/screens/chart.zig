// imports: 22
//! Plano de contas: the tree of the five roots, each account with its type, and no balance (so it needs the accounts
//! alone, never the transactions); open and close the groups; the tools of a row are icons: a green "+" adds under it
//! (a root has only this one), a pencil changes it, a padlock inactivates or reactivates it, a red trash can deletes it.
const std = @import("std");

const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const removals = @import("infrastructure/ui/screens/dialog/account_removal.zig");
const forms = @import("infrastructure/ui/screens/form/account_form.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const tables = @import("infrastructure/ui/widgets/table.zig");
const trees = @import("infrastructure/ui/widgets/tree.zig");

const columns = [_]tables.Column{
    .{ .title = messages.text("chart.ui.column.account") },
    .{ .title = messages.text("chart.ui.type"), .width = .{ .fixed = 130 } },
    .{ .title = "", .width = .{ .fixed = 140 } },
};

pub const Chart = struct {
    /// The groups closed; the others show their accounts. The groups of the second level start closed.
    tree: trees.Tree(Id),
    gpa: std.mem.Allocator,
    form: forms.Form,
    removal: removals.Removal,
    said: contexts.Note = .{},

    pub fn init(gpa: std.mem.Allocator) Chart {
        return .{ .gpa = gpa, .tree = .init(gpa), .form = .init(gpa), .removal = .init(gpa) };
    }

    pub fn deinit(self: *Chart) void {
        self.tree.deinit();
        self.form.deinit();
        self.removal.deinit();
    }

    /// Forgets which groups are closed: the next time the screen shows, the second level starts closed again.
    pub fn reset(self: *Chart) void {
        self.tree.reset();
    }

    pub fn build(self: *Chart, ui: *Ui, theme: *const themes.Theme, outer: *Context) !void {
        if (outer.source) |source| source.sync(outer.scratch, false);
        var context = outer.through();

        const unavailable = @import("infrastructure/ui/screens/unavailable.zig");
        if (context.source) |source| {
            if (context.shown == null) return unavailable.screen(ui, theme, source);
        }
        try self.seed(&context);
        self.tree.searching = context.search.len > 0;
        if (context.acted) try self.form.create(&context, null);
        _ = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        _ = try ui.open(.{ .name = "tree" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.medium) });
        if (context.source) |source| try unavailable.failure(ui, theme, source);
        try self.table(ui, theme, &context);
        try ui.close();
        try ui.close();
    }

    pub fn overlays(self: *Chart, ui: *Ui, theme: *const themes.Theme, outer: *Context) !void {
        var context = outer.through();
        if (context.source != null and context.shown == null) return;
        _ = try self.form.build(ui, theme, &context);
        try self.removal.build(ui, theme, &context);
    }

    /// Closes, once, the groups right under the roots.
    fn seed(self: *Chart, context: *const Context) !void {
        if (self.tree.seeded) return;
        const pickers = @import("infrastructure/ui/screens/account_list.zig");
        const chart = context.chart();
        var groups: std.ArrayList(Id) = .empty;
        for (try chart.ordered(context.scratch, try chart.rootIds(context.scratch))) |id| {
            if (pickers.depthOf(context, id) == 1 and chart.hasChildren(id)) try groups.append(context.scratch, id);
        }
        try self.tree.seed(groups.items);
    }

    fn table(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const shown = try self.visible(context);
        const range = try tables.begin(ui, theme, .{ .name = "accounts" }, &columns, &self.tree.scroll, shown.len);
        for (shown[range.first..range.end], range.first..) |id, index| {
            const state = try tables.row(ui, theme, index, false);
            try self.row(ui, theme, context, id);
            try tables.endRow(ui);
            try self.tree.rowClicked(state, id, context.chart().hasChildren(id));
        }
        try tables.end(ui);
    }

    /// The accounts whose groups are all open, in the tree's order.
    fn visible(self: *const Chart, context: *const Context) ![]const Id {
        const chart = context.chart();
        var result: std.ArrayList(Id) = .empty;
        const ordered = try chart.ordered(context.scratch, try chart.rootIds(context.scratch));
        if (context.search.len == 0) {
            for (ordered) |id| {
                if (!self.hidden(context, id)) try result.append(context.scratch, id);
            }
            return result.items;
        }
        // Searching: the matches show even under closed groups, and so do their parents.
        var wanted: std.AutoHashMapUnmanaged(Id, void) = .empty;
        for (ordered) |id| {
            // The name on the screen: a root has one of its own.
            if (!context.matches(context.name(id))) continue;
            var account = chart.get(id);
            try wanted.put(context.scratch, id, {});
            while (chart.parentOf(account)) |parent| : (account = parent) try wanted.put(context.scratch, parent.id, {});
        }
        for (ordered) |id| {
            if (wanted.contains(id)) try result.append(context.scratch, id);
        }
        return result.items;
    }

    fn hidden(self: *const Chart, context: *const Context, id: Id) bool {
        const chart = context.chart();
        var account = chart.get(id);
        while (chart.parentOf(account)) |parent| : (account = parent) {
            if (self.tree.isClosed(parent.id)) return true;
        }
        return false;
    }

    fn row(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *Context, id: Id) !void {
        const chart = context.chart();
        const account = chart.get(id);
        try self.nameCell(ui, theme, context, id);
        const root = chart.parentOf(account) == null;

        const names = @import("infrastructure/ui/screens/names.zig");
        try tables.cell(ui, theme, &columns, 1, if (root) "" else names.types.get(account.type));
        const gap = ui.px(theme.space.small);
        _ = try ui.open(.{ .index = 2 }, .{ .axis = .row, .width = columns[2].size(ui), .justify = .end, .cross = .center, .gap = gap });
        try self.tools(context, ui, theme, id, root);
        try ui.close();
    }

    // parameters: 5
    fn nameCell(self: *Chart, ui: *Ui, theme: *const themes.Theme, context: *const Context, id: Id) !void {
        const chart = context.chart();
        const account = chart.get(id);

        const pickers = @import("infrastructure/ui/screens/account_list.zig");
        const depth: i32 = @intCast(pickers.depthOf(context, id));
        const padding: uis.Insets = .{ .left = ui.px(depth * 20) };
        _ = try ui.open(.{ .index = 0 }, .{ .axis = .row, .width = .{ .grow = 1 }, .padding = padding, .cross = .center, .gap = ui.px(6) });
        if (chart.hasChildren(id) and !self.tree.searching) try self.tree.toggle(ui, theme, id) else try trees.Tree(Id).spacer(ui);

        const texts = @import("infrastructure/ui/widgets/text.zig");
        const kind_: texts.Kind = if (chart.parentOf(account) == null) .strong else .body;
        const color = if (account.inactive) theme.palette.muted else null;
        try texts.label(ui, theme, .{ .name = "name" }, context.name(id), .{ .kind = kind_, .color = color });

        const badges = @import("infrastructure/ui/widgets/badge.zig");
        if (account.inactive) try badges.badge(ui, theme, .{ .name = "inactive" }, messages.text("chart.ui.inactive"), .neutral);
        try ui.close();
    }

    // parameters: 6
    fn tools(self: *Chart, context: *Context, ui: *Ui, theme: *const themes.Theme, id: Id, root: bool) !void {
        const icons = @import("infrastructure/ui/widgets/icon.zig");
        if (try icons.button(ui, theme, .{ .name = "add" }, .add)) try self.form.create(context, id);
        if (root) return;
        const account = context.chart().get(id);
        if (try icons.button(ui, theme, .{ .name = "edit" }, .edit)) try self.form.change(context, id);
        const padlock: icons.Icon = if (account.inactive) .unlock else .lock;
        if (try icons.button(ui, theme, .{ .name = "freeze" }, padlock)) try self.freeze(context, id, !account.inactive);
        if (try icons.button(ui, theme, .{ .name = "delete" }, .delete)) self.removal.ask(id);
    }

    pub fn freeze(self: *Chart, context: *Context, id: Id, inactive: bool) !void {
        const actions = @import("infrastructure/ui/shell/actions.zig");
        const refused = if (context.facade()) |mirror|
            try mirror.freeze(id, inactive)
        else
            try actions.freezeAccount(context.book, context.scratch, id, inactive);
        self.said.len = 0;
        if (refused) |found| {
            self.said.set(try context.refusal(found));
            context.warn(self.said.text());
        }
    }
};
