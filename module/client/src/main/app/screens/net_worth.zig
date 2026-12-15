// imports: 14
//! Patrimônio: what is owned and owed in the year of the top bar, only the realized. Ativo, passivo, patrimônio
//! líquido and how much it grew, at the end of the last month gone by; the net worth of each month in bars; what the
//! assets are made of; and the balance of every account month by month, with how much it changed in the year.
const std = @import("std");
const date = @import("domain/date.zig");
const money = @import("domain/money.zig");
const worths = @import("domain/report/net_worth.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const texts = @import("ui/widgets/text.zig");
const cards = @import("ui/widgets/card.zig");
const charts = @import("ui/widgets/chart.zig");
const grids = @import("ui/widgets/grid.zig");
const contexts = @import("app/screens/context.zig");
const statements = @import("app/screens/statement.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Money = money.Money;
const Report = worths.NetWorth;

const titles = contexts.months ++ [_][]const u8{"Variação"};

pub const NetWorth = struct {
    /// Scrolled to the end at first: the last months and the change.
    scroll: grids.Scroll = .{ .left = 1 << 30 },

    pub fn build(self: *NetWorth, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const found = try reportOf(context);
        const last = lastOf(context);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try figures(ui, theme, context, &found, last);
        _ = try ui.open(.{ .name = "charts" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        try worth(ui, theme, context, &found);
        try composition(ui, theme, context, &found, last);
        try ui.close();
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        _ = try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, try rowsOf(context, &found));
        try ui.close();
    }
};

// coverage: off
/// The year of the top bar: twelve months are never refused.
fn reportOf(context: *const Context) !Report {
    const first: date.YearMonth = .{ .year = context.period.year, .month = 1 };
    return switch (try worths.netWorth(context.book.ledger(), context.scratch, first, 12)) {
        .done => |found| found,
        .refused => error.NoReport,
    };
}

/// The month of the figures: that of today in its year, December in a year gone by, January in one to come.
pub fn lastOf(context: *const Context) usize {
    const months = date.until(.{ .year = context.period.year, .month = 1 }, date.monthOf(context.today));
    return @intCast(std.math.clamp(months, 0, 11));
}

/// What the roots of one side hold at the end of month `last`.
fn side(context: *const Context, found: *const Report, liability: bool, last: usize) Money {
    var total: Money = .zero;
    for (found.rows) |row| {
        if (row.liability == liability and context.depth(row.account) == 0) total = total.plus(row.months[last].balance);
    }
    return total;
}

// parameters: 5
fn figures(ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, last: usize) !void {
    const worth_now = found.worth[last];
    const grown = worth_now.minus(found.previous);
    const p = theme.palette;
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
    try cards.stat(ui, theme, .{ .name = "assets" }, .{ .label = "Ativo", .value = try context.amount(side(context, found, false, last)) });
    try cards.stat(ui, theme, .{ .name = "debts" }, .{ .label = "Passivo", .value = try context.amount(side(context, found, true, last)) });
    try cards.stat(ui, theme, .{ .name = "worth" }, .{ .label = "Patrimônio líquido", .value = try context.amount(worth_now) });
    // With nothing before the year, a share of it means nothing.
    const note = if (found.previous.cents == 0) "" else try contexts.percent(context.scratch, grown.cents, @intCast(@abs(found.previous.cents)));
    const color = if (grown.cents < 0) p.negative else p.positive;
    const figure: cards.Stat = .{ .label = "Crescimento no ano", .value = try context.amount(grown), .color = color, .note = note };
    try cards.stat(ui, theme, .{ .name = "grown" }, figure);
    try ui.close();
}

/// The net worth at the end of each month.
fn worth(ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report) !void {
    const values = try context.scratch.alloc(i64, found.worth.len);
    for (values, found.worth) |*value, each| value.* = each.cents;
    try cards.begin(ui, theme, .{ .name = "worth" }, .{ .width = .{ .grow = 2 } });
    try texts.label(ui, theme, .{ .name = "label" }, "Patrimônio líquido por mês", .{ .kind = .caption, .width = .{ .grow = 1 } });
    try charts.bars(ui, theme, .{ .name = "bars" }, &contexts.months, values, null);
    try cards.end(ui);
}

/// The groups of the assets, each with its share.
// parameters: 5
fn composition(ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, last: usize) !void {
    const whole = side(context, found, false, last);
    try cards.begin(ui, theme, .{ .name = "composition" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, "Composição do ativo", .{ .kind = .caption, .width = .{ .grow = 1 } });
    var index: usize = 0;
    for (found.rows) |row| {
        if (row.liability or context.depth(row.account) != 1) continue;
        const balance = row.months[last].balance;
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
        const dot: uis.Size = .{ .fixed = ui.px(8) };
        _ = try ui.leaf(.{ .name = "dot" }, .{ .width = dot, .height = dot });
        try ui.paint(.{ .fill = .{ .color = statements.colorOf(context, row.account), .radius = 4 } });
        try texts.label(ui, theme, .{ .name = "name" }, context.name(row.account), .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "share" }, try contexts.percent(context.scratch, balance.cents, whole.cents), .{ .kind = .muted });
        try texts.label(ui, theme, .{ .name = "value" }, try context.amount(balance), .{ .kind = .strong });
        try ui.close();
        index += 1;
    }
    try cards.end(ui);
}

fn rowsOf(context: *Context, found: *const Report) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;
    for (found.rows) |row| {
        const name = context.name(row.account);
        if (!context.matches(name)) continue;
        const depth = context.depth(row.account);
        const cells = try context.scratch.alloc(grids.Cell, titles.len);
        for (row.months, 0..) |month, index| cells[index] = .{ .text = try context.amount(month.balance) };
        cells[12] = .{ .text = try context.amount(row.variation) };
        const dot = if (depth == 1) statements.colorOf(context, row.account) else null;
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
    }
    return rows.items;
}
