// imports: 20
//! Extrato: the month of an account with a statement. The accounts as chips; saldo inicial, entradas, saídas and saldo
//! final (with what is planned); the entries realized, planned or both; a click opens the drawer of one, the boxes
//! pick some to add them up. Lançar, in the top bar, writes a new one.
const std = @import("std");

const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const entries = @import("infrastructure/ui/screens/dialog/entry_form.zig");
const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
const statements = @import("domain/ledger/statement.zig");
const Line = statements.Line;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const badges = @import("infrastructure/ui/widgets/badge.zig");
const buttons = @import("infrastructure/ui/widgets/button.zig");
const cards = @import("infrastructure/ui/widgets/card.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const tables = @import("infrastructure/ui/widgets/table.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const columns = [_]tables.Column{
    .{ .title = "", .width = .{ .fixed = 36 } },
    .{ .title = "Data", .width = .{ .fixed = 100 } },
    .{ .title = "Descrição" },
    .{ .title = "Categoria", .width = .{ .fixed = 220 } },
    .{ .title = "Situação", .width = .{ .fixed = 110 } },
    .{ .title = "Valor", .width = .{ .fixed = 130 }, .alignment = .right },
};

const shows = [_][]const u8{ "Realizado", "Realizado + planejado", "Planejado" };

pub const Statement = struct {
    gpa: std.mem.Allocator,
    /// The account chosen; the first with a statement when null or gone.
    account: ?Id = null,
    /// What the table shows: 0 realized, 1 both, 2 planned.
    show: usize = 1,
    scroll: lists.Scroll = .{},
    /// The entries picked to add up.
    picked: std.AutoArrayHashMapUnmanaged(Id, void) = .empty,
    drawer: drawers.Drawer = .{},
    entry: entries.Entry,

    pub fn init(gpa: std.mem.Allocator) Statement {
        return .{ .gpa = gpa, .entry = .init(gpa) };
    }

    pub fn deinit(self: *Statement) void {
        self.picked.deinit(self.gpa);
        self.entry.deinit();
    }

    pub fn build(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const accounts = try statementAccounts(context);
        const account = self.scope(accounts);
        if (context.acted) try self.entry.create(context, account);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const chosen = account orelse return none(ui, theme);
        try self.chips(ui, theme, context, accounts, chosen);
        const found = try monthOf(context, chosen);
        try figures(ui, theme, context, &found);

        const tabs = @import("infrastructure/ui/widgets/tabs.zig");
        _ = try tabs.tabs(ui, theme, .{ .name = "show" }, &shows, &self.show);
        try self.table(ui, theme, context, &found);
        try self.foot(ui, theme, context, &found);
        try ui.close();
    }

    pub fn overlays(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        if (try self.entry.build(ui, theme, context)) self.picked.clearRetainingCapacity();
        const account = self.scope(try statementAccounts(context)) orelse return;
        try self.drawer.build(ui, theme, context, &self.entry, account);
    }

    fn scope(self: *Statement, accounts: []const Id) ?Id {
        if (self.account) |id| {
            for (accounts) |each| if (ids.eql(each, id)) return id;
        }
        self.account = if (accounts.len > 0) accounts[0] else null;
        return self.account;
    }

    // parameters: 6
    fn chips(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *const Context, accounts: []const Id, chosen: Id) !void {
        _ = try ui.open(.{ .name = "accounts" }, .{ .axis = .row, .gap = ui.px(theme.space.small) });
        for (accounts, 0..) |id, index| {
            var on = ids.eql(id, chosen);
            if (try badges.chip(ui, theme, .{ .index = index }, context.name(id), &on)) {
                self.account = id;
                self.picked.clearRetainingCapacity();
            }
        }
        try ui.close();
    }

    // parameters: 5
    fn table(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const statements.Statement) !void {
        const shown = try self.visible(context, found);
        const range = try tables.begin(ui, theme, .{ .name = "entries" }, &columns, &self.scroll, shown.len);
        for (shown[range.first..range.end], range.first..) |line, index| {
            const open = if (self.drawer.shown) |id| ids.eql(id, line.tx.id) else false;
            const state = try tables.row(ui, theme, index, open);
            try self.row(ui, theme, context, .{ .statement = found, .line = line });
            try tables.endRow(ui);
            if (state.clicked) self.drawer.show(line.tx.id);
        }
        try tables.end(ui);
    }

    /// The lines of the tab that have the search.
    fn visible(self: *const Statement, context: *const Context, found: *const statements.Statement) ![]const Line {
        var result: std.ArrayList(Line) = .empty;
        for (found.lines) |line| {
            const realized = line.realized();
            if (self.show == 0 and !realized or self.show == 2 and realized) continue;
            if (!context.matches(line.tx.shown())) continue;
            try result.append(context.scratch, line);
        }
        return result.items;
    }

    const Row = struct { statement: *const statements.Statement, line: Line };

    fn row(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, it: Row) !void {
        const id = it.line.tx.id;
        _ = try ui.open(.{ .index = 0 }, .{ .width = columns[0].width });
        var on = self.picked.contains(id);
        if (try buttons.checkbox(ui, theme, .{ .name = "pick" }, &on, "")) try self.flip(id, on);
        try ui.close();
        try tables.cell(ui, theme, &columns, 1, try contexts.day(context.scratch, it.line.tx.effective(it.line.legs[0])));
        try tables.cell(ui, theme, &columns, 2, it.line.tx.shown());
        try category(ui, theme, context, it);
        _ = try ui.open(.{ .index = 4 }, .{ .width = columns[4].width });
        const realized = it.line.realized();
        try badges.badge(ui, theme, .{ .name = "badge" }, if (realized) "Realizado" else "Planejado", if (realized) .neutral else .warning);
        try ui.close();
        const value = it.statement.value(context.book.ledger(), it.line);
        const color = if (value.cents < 0) theme.palette.negative else theme.palette.positive;
        try tables.coloredCell(ui, theme, &columns, 5, try context.amount(value), color);
    }

    fn flip(self: *Statement, id: Id, on: bool) !void {
        if (on) try self.picked.put(self.gpa, id, {}) else _ = self.picked.swapRemove(id);
    }

    /// The sum of the entries picked, and a way to drop them.
    // parameters: 5
    fn foot(self: *Statement, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const statements.Statement) !void {
        const money = @import("domain/shared/money.zig");
        var total: money.Money = .zero;
        var count: usize = 0;
        for (found.lines) |line| {
            if (!self.picked.contains(line.tx.id)) continue;
            total = total.plus(found.value(context.book.ledger(), line));
            count += 1;
        }
        if (count == 0) return;
        _ = try ui.open(.{ .name = "foot" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.large) });
        const text = try std.fmt.allocPrint(context.scratch, "{d} selecionados, soma {s}", .{ count, try context.amount(total) });
        try texts.label(ui, theme, .{ .name = "sum" }, text, .{ .kind = .strong, .width = .{ .grow = 1 } });
        if (try buttons.button(ui, theme, .{ .name = "clear" }, "Limpar seleção", .{ .kind = .quiet })) self.picked.clearRetainingCapacity();
        try ui.close();
    }
};

/// The accounts with a statement and in use, in the tree's order.
pub fn statementAccounts(context: *const Context) ![]const Id {
    const chart = context.chart();
    var result: std.ArrayList(Id) = .empty;

    const kind = @import("domain/ledger/kind.zig");
    for (try chart.ordered(context.scratch, try chart.rootIds(context.scratch))) |id| {
        const account = chart.get(id);
        if (kind.flags(account.type).statement and !account.inactive) try result.append(context.scratch, id);
    }
    return result.items;
}

// coverage: off
/// The month of `account`, which has a statement: the chips offer no other, so the ledger doesn't refuse it.
fn monthOf(context: *const Context, account: Id) !statements.Statement {
    return switch (try statements.month(context.book.ledger(), context.scratch, account, context.period)) {
        .done => |found| found,
        .refused => error.NoStatement,
    };
}

fn none(ui: *Ui, theme: *const themes.Theme) !void {
    try cards.begin(ui, theme, .{ .name = "none" }, .{ .width = .fit });
    try texts.label(ui, theme, .{ .name = "title" }, "Nenhuma conta com extrato", .{ .kind = .title });
    const text = "Crie no plano de contas uma conta bancária, de dinheiro, cartão de crédito ou corretora.";
    try texts.label(ui, theme, .{ .name = "text" }, text, .{ .kind = .muted });
    try cards.end(ui);
    try ui.close();
}

/// Saldo inicial, entradas, saídas and saldo final, with the planned.
fn figures(ui: *Ui, theme: *const themes.Theme, context: *const Context, found: *const statements.Statement) !void {
    const ledger = context.book.ledger();
    var planned = found.pending;
    for (found.lines) |line| {
        if (!line.realized()) planned = planned.plus(found.value(ledger, line));
    }
    const closing = found.closing(ledger);
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
    try cards.stat(ui, theme, .{ .name = "opening" }, .{ .label = "Saldo inicial", .value = try context.amount(found.opening) });
    const p = theme.palette;
    try cards.stat(ui, theme, .{ .name = "in" }, .{ .label = "Entradas", .value = try context.amount(found.increases(ledger)), .color = p.positive });
    try cards.stat(ui, theme, .{ .name = "out" }, .{ .label = "Saídas", .value = try context.amount(found.decreases(ledger)), .color = p.negative });
    const note = try std.fmt.allocPrint(context.scratch, "Projetado {s}", .{try context.amount(closing.plus(planned))});
    try cards.stat(ui, theme, .{ .name = "closing" }, .{ .label = "Saldo final", .value = try context.amount(closing), .note = note });
    try ui.close();
}

/// The other side of the entry, with the color of its group.
fn category(ui: *Ui, theme: *const themes.Theme, context: *Context, it: Statement.Row) !void {
    const others = try it.statement.counterparts(context.book.ledger(), context.scratch, it.line);
    _ = try ui.open(.{ .index = 3 }, .{ .axis = .row, .width = columns[3].width, .cross = .center, .gap = ui.px(theme.space.medium) });
    const first = (try std.mem.concat(context.scratch, Id, &.{ others, &.{it.statement.account} }))[0];
    try badges.dot(ui, .{ .name = "dot" }, colorOf(context, first));
    try texts.label(ui, theme, .{ .name = "name" }, context.name(first), .{ .width = .{ .grow = 1 } });
    try ui.close();
}

/// The color of the group (under a root) the account is in, by the group's place among the groups.
pub fn colorOf(context: *const Context, id: Id) uis.Color {
    const chart = context.chart();
    var account = chart.get(id);
    while (chart.parentOf(account)) |parent| {
        if (chart.parentOf(parent) == null) break;
        account = parent;
    }
    var index: usize = 0;
    for (chart.accounts.values()) |*each| {
        if (ids.eql(each.id, account.id)) break;
        const parent = chart.parentOf(each) orelse continue;
        if (chart.parentOf(parent) == null) index += 1;
    }
    return themes.series[index % themes.series.len];
}
