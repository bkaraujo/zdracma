//! The functions of `screens/form/statement`; the types name the ones that are their methods.
const std = @import("std");

const entries_use = @import("application/entries.zig");
const Line = entries_use.Line;
const statements = @import("domain/ledger.zig").statement;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const messages = @import("domain/shared.zig").messages;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/form/statement/types.zig");
const Statement = types.Statement;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets.zig").button;
const cards = @import("infrastructure/ui/widgets.zig").card;
const tables = @import("infrastructure/ui/widgets.zig").table;
const texts = @import("infrastructure/ui/widgets.zig").text;

/// The columns of the entries, by the indexes `row` and `description` use.
const columns = [_]tables.Column{
    .{ .title = messages.text("entry.ui.date"), .width = .{ .fixed = 100 } },
    .{ .title = messages.text("statement.ui.column.account"), .width = .{ .upto = .{ .most = 170, .weight = 170 } } },
    .{ .title = messages.text("entry.ui.description"), .width = .{ .grow = 250 } },
    .{ .title = messages.text("entry.ui.value"), .width = .{ .upto = .{ .most = 120, .weight = 190 } }, .alignment = .right },
    .{ .title = messages.text("statement.ui.column.actions"), .width = .{ .fixed = 80 }, .alignment = .right },
};

/// The labels of what is counted, as `Statement.show` numbers them.
const shows = [_][]const u8{
    messages.text("statement.ui.show.realized"),
    messages.text("statement.ui.show.both"),
    messages.text("statement.ui.show.planned"),
};

/// The groups of the accounts at the left, as their titles show.
const groups = [_]struct { []const u8, entries_use.Group }{
    .{ messages.text("statement.ui.heading.bank"), .bank },
    .{ messages.text("statement.ui.heading.credit"), .credit },
    .{ messages.text("statement.ui.heading.broker"), .broker },
};

/// The left column, logical pixels.
const side = 220;

pub fn init(gpa: std.mem.Allocator) Statement {
    return .{ .gpa = gpa, .drawer = .init(gpa), .entry = .init(gpa), .report = .init(gpa) };
}

pub fn deinit(self: *Statement) void {
    if (self.chosen) |list| self.gpa.free(list);
    self.drawer.deinit();
    self.entry.deinit();
    self.report.deinit();
}

/// When the drawer wants its next frame while it moves.
pub fn wake(self: *const Statement, now: i64) ?i64 {
    return self.drawer.wake(now);
}

pub fn build(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
    const found = try self.report.get(context, .{ .statement = .{
        .month = context.period,
        .show = showOf(self.show),
        .checked = self.chosen,
        .picks = self.picks,
    } });
    if (context.acted) try self.entry.create(context);
    const gap = ui.px(theme.space.large);
    _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });

    const reported = @import("infrastructure/ui/screens/form/reported.zig");
    const view = switch (found) {
        .ready => |report| &report.statement,
        else => {
            try reported.placeholder(ui, theme, found);
            return ui.close();
        },
    };
    if (view.accounts.len == 0) return none(ui, theme);
    _ = try ui.open(.{ .name = "columns" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
    _ = try ui.open(.{ .name = "side" }, .{ .width = .{ .fixed = ui.px(side) }, .height = .{ .grow = 1 }, .gap = gap });
    const tabs = @import("infrastructure/ui/widgets.zig").tabs;
    _ = try tabs.stack(ui, theme, .{ .name = "show" }, &shows, &self.show);
    try accountList(self, ui, theme, view);
    try ui.close();
    _ = try ui.open(.{ .name = "main" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
    if (view.figures) |sums| {
        try figures(ui, theme, context, sums);
        const shown = try visible(context, view.lines);
        try table(self, ui, theme, context, shown);
        if (shown.len == 0) try texts.label(ui, theme, .{ .name = "empty" }, messages.text("statement.ui.empty"), .{ .kind = .muted });
        try foot(ui, theme, context, shown.len);
    } else {
        try texts.label(ui, theme, .{ .name = "empty" }, messages.text("statement.ui.unchecked"), .{ .kind = .muted });
    }
    try ui.close();
    try ui.close();
    try ui.close();
}

pub fn overlays(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
    _ = try self.entry.build(ui, theme, context);
    try self.drawer.build(ui, theme, context, &self.removal);
    if (try self.removal.build(ui, theme, context)) {
        self.drawer.close();
        context.book.say(messages.text("entry.ui.removed"));
    }
}

/// The accounts by group, each with its box, in a list that scrolls (with a bar) when they do not all fit.
fn accountList(self: *Statement, ui: *Ui, theme: *const themes.Theme, view: *const entries_use.Statement) !void {
    const accounts = view.accounts;
    try cards.begin(ui, theme, .{ .name = "accounts" }, .{ .height = .{ .grow = 1 } });
    var flat: std.ArrayList(Statement.Place) = .empty;
    const scratch = ui.scratch;
    for (groups) |group| {
        const first = flat.items.len;
        try flat.append(scratch, .{ .title = group[0] });
        for (accounts, 0..) |each, index| {
            if (each.group == group[1]) try flat.append(scratch, .{ .account = index });
        }
        if (flat.items.len == first + 1) _ = flat.pop();
    }

    const lists = @import("infrastructure/ui/widgets.zig").list;
    const rows: lists.Rows = .{ .count = flat.items.len, .height = ui.px(theme.row) };
    const range = try lists.begin(ui, theme, .{ .name = "list" }, &self.accounts_scroll, rows, .{ .bar = true });
    for (flat.items[range.first..range.end], range.first..) |item, place| {
        switch (item) {
            .title => |text| try heading(ui, theme, place, text),
            .account => |index| try account(self, ui, theme, view, .{ .at = index, .index = place }),
        }
    }
    try lists.endBar(ui);
    try cards.end(ui);
}

fn heading(ui: *Ui, theme: *const themes.Theme, place: usize, text: []const u8) !void {
    _ = try ui.open(.{ .index = place }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .fixed = ui.px(theme.row) }, .cross = .center });
    try texts.label(ui, theme, .{ .name = "title" }, text, .{ .kind = .tag });
    try ui.close();
}

fn account(self: *Statement, ui: *Ui, theme: *const themes.Theme, view: *const entries_use.Statement, member: Statement.Member) !void {
    const each = view.accounts[member.at];
    const height: uis.Size = .{ .fixed = ui.px(theme.row) };
    const box: uis.Box = .{ .axis = .row, .width = .{ .grow = 1 }, .height = height, .cross = .center, .gap = ui.px(theme.space.small) };
    _ = try ui.open(.{ .index = member.index }, box);
    var on = each.checked;
    if (try buttons.checkboxOf(ui, theme, .{ .name = "box" }, &on, .{ .text = each.name, .width = .{ .grow = 1 } })) {
        try pick(self, view.accounts, each.id, on);
    }
    try ui.close();
}

/// Counts `accounts` as they are checked, `id` as `on`.
fn pick(self: *Statement, accounts: []const entries_use.StatementAccount, id: Id, on: bool) !void {
    var list: std.ArrayList(Id) = .empty;
    errdefer list.deinit(self.gpa);
    for (accounts) |each| {
        if (if (ids.eql(each.id, id)) on else each.checked) try list.append(self.gpa, each.id);
    }
    const fresh = try list.toOwnedSlice(self.gpa);
    if (self.chosen) |old| self.gpa.free(old);
    self.chosen = fresh;
    self.picks +%= 1;
}

/// Saldo inicial, entradas, saídas and saldo final of what is counted.
fn figures(ui: *Ui, theme: *const themes.Theme, context: *const Context, sums: statements.Figures) !void {
    const gap = ui.px(theme.space.large);
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = gap });
    const p = theme.palette;
    try cards.stat(ui, theme, .{ .name = "opening" }, .{
        .label = messages.text("statement.ui.opening"),
        .value = try context.amount(sums.opening),
    });
    const increases = try std.fmt.allocPrint(context.scratch, "+ {s}", .{try context.amount(sums.increases)});
    try cards.stat(ui, theme, .{ .name = "in" }, .{ .label = messages.text("statement.ui.increases"), .value = increases, .color = p.positive });
    const decreases = try std.fmt.allocPrint(context.scratch, "− {s}", .{try context.amount(sums.decreases.negated())});
    try cards.stat(ui, theme, .{ .name = "out" }, .{ .label = messages.text("statement.ui.decreases"), .value = decreases, .color = p.negative });
    const closing: cards.Stat = .{
        .label = messages.text("statement.ui.closing"),
        .value = try context.amount(sums.closing()),
        .highlight = true,
    };
    try cards.stat(ui, theme, .{ .name = "closing" }, closing);
    try ui.close();
}

/// The lines that have the search.
fn visible(context: *const Context, lines: []const Line) ![]const Line {
    var result: std.ArrayList(Line) = .empty;
    for (lines) |line| {
        if (!context.matches(line.name) and !context.matches(line.original)) continue;
        try result.append(context.scratch, line);
    }
    return result.items;
}

fn table(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, lines: []const Line) !void {
    const height = ui.px(theme.row * 2 - 6);
    const range = try tables.tall(ui, theme, .{ .name = "entries" }, &columns, &self.scroll, .{ .count = lines.len, .height = height });
    for (lines[range.first..range.end], range.first..) |line, index| {
        const shown = if (self.drawer.shown) |id| ids.eql(id, line.transaction) else false;
        const state = try tables.rowOf(ui, theme, index, shown, height);
        try row(self, ui, theme, context, line);
        try tables.endRow(ui);
        if (state.clicked) try reveal(self, context, line.transaction, false);
    }
    try tables.end(ui);
}

/// Opens the drawer on the entry, its fields free when `editing`.
fn reveal(self: *Statement, context: *const Context, id: Id, editing: bool) !void {
    const found = context.ledger().transactions.find(id) orelse return;
    try self.drawer.show(context, found, editing);
}

fn row(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, line: Line) !void {
    try tables.cell(ui, theme, &columns, 0, try contexts.day(context.scratch, line.day));
    try tables.cell(ui, theme, &columns, 1, line.accounts);
    try description(self, ui, theme, context, line);
    const value = line.value;
    const color = if (value.cents < 0) theme.palette.negative else theme.palette.positive;
    const sign = if (value.cents < 0) "− " else "+ ";
    const magnitude = if (value.cents < 0) value.negated() else value;
    const shown = try std.fmt.allocPrint(context.scratch, "{s}{s}", .{ sign, try context.amount(magnitude) });
    try tables.coloredCell(ui, theme, &columns, 3, shown, color);
    const box: uis.Box = .{ .axis = .row, .width = columns[4].size(ui), .justify = .end, .gap = ui.px(theme.space.small) };
    _ = try ui.open(.{ .index = 4 }, box);

    const icons = @import("infrastructure/ui/widgets.zig").icon;
    if (try icons.button(ui, theme, .{ .name = "edit" }, .edit)) try reveal(self, context, line.transaction, true);
    if (try icons.button(ui, theme, .{ .name = "delete" }, .delete)) self.removal.ask(line.transaction);
    try ui.close();
}

/// The category's path, with Planejado and the installment beside it, and the title of the drawer under it.
fn description(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, line: Line) !void {
    _ = try ui.open(.{ .index = 2 }, .{ .width = columns[2].size(ui), .gap = ui.px(2) });
    _ = try ui.open(.{ .name = "top" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.small) });
    try texts.label(ui, theme, .{ .name = "path" }, line.path, .{ .kind = .strong, .yields = true });

    const states = @import("infrastructure/ui/screens/status.zig");
    if (line.planned) try states.badge(ui, theme, .{ .name = "planned" }, false);

    const badges = @import("infrastructure/ui/widgets.zig").badge;
    if (line.count > 0) {
        const text = try std.fmt.allocPrint(context.scratch, "{d}/{d}", .{ line.number, line.count });
        try badges.badge(ui, theme, .{ .name = "installment" }, text, .neutral);
    }
    try ui.close();
    if (try buttons.cutLink(ui, theme, .{ .name = "name" }, line.name)) try reveal(self, context, line.transaction, false);
    try ui.close();
}

fn showOf(index: usize) statements.Show {
    return switch (index) {
        0 => .realized,
        2 => .planned,
        else => .both,
    };
}

/// "N lançamentos em dezembro".
fn foot(ui: *Ui, theme: *const themes.Theme, context: *const Context, count: usize) !void {
    const shells = @import("infrastructure/ui/shell.zig");
    const args = [_]@import("commons/i18n.zig").Arg{
        .{ .name = "count", .value = .{ .plain = @intCast(count) } },
        .{ .name = "month", .value = .{ .text = shells.month_names[context.period.month - 1] } },
    };
    const text = if (count == 1)
        try messages.fill(context.scratch, "statement.ui.foot.one", &args)
    else
        try messages.fill(context.scratch, "statement.ui.foot.many", &args);
    const line = try std.fmt.allocPrint(context.scratch, "{s} · {s}", .{ text, messages.text("statement.ui.newest_first") });
    try texts.label(ui, theme, .{ .name = "foot" }, line, .{ .kind = .muted });
}

fn none(ui: *Ui, theme: *const themes.Theme) !void {
    try cards.begin(ui, theme, .{ .name = "none" }, .{ .width = .fit });
    try texts.label(ui, theme, .{ .name = "title" }, messages.text("statement.ui.none"), .{ .kind = .title });
    const text = messages.text("statement.ui.none.hint");
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
    try ui.close();
}
