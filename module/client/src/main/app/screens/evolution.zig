// imports: 13
//! Evolução: income and expense month by month in the year of the top bar. The expense of each group in stacked bars
//! with a dashed line at the monthly average; then every account in a grid (the months scroll sideways) with its total
//! and average, an expense month well above its average tinted as bad and well below as good. The average is of the
//! months gone by since the first with any movement, so a book started mid-year is not averaged with empty months.
const std = @import("std");
const date = @import("domain/date.zig");
const money = @import("domain/money.zig");
const evolutions = @import("domain/report/evolution.zig");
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
const Report = evolutions.Evolution;

const titles = contexts.months ++ [_][]const u8{ "Total", "Média" };

pub const Evolution = struct {
    /// Scrolled to the end at first: the last months, the total and the average.
    scroll: grids.Scroll = .{ .left = 1 << 30 },

    pub fn build(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const found = try reportOf(context);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const window = windowOf(context, &found);
        try groups(ui, theme, context, &found, window);
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        _ = try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, try rowsOf(theme, context, &found, window));
        try ui.close();
    }
};

// coverage: off
/// The year of the top bar: twelve months are never refused.
fn reportOf(context: *const Context) !Report {
    const spec: evolutions.Spec = .{ .first = .{ .year = context.period.year, .month = 1 }, .span = 12, .today = context.today };
    return switch (try evolutions.evolution(context.book.ledger(), context.scratch, spec)) {
        .done => |found| found,
        .refused => error.NoReport,
    };
}

/// The months the average is of: from the first with any movement to the last gone by.
pub const Window = struct {
    first: usize,
    end: usize,

    pub fn average(self: Window, row: evolutions.Row) money.Money {
        if (self.end <= self.first) return .zero;
        var total: money.Money = .zero;
        for (row.values[self.first..self.end]) |value| total = total.plus(value);
        return total.halfUp(@intCast(self.end - self.first));
    }
};

fn windowOf(context: *const Context, found: *const Report) Window {
    var first: usize = found.elapsed;
    for (found.rows) |row| {
        if (depthOf(context, row) != 0) continue;
        for (row.values[0..found.elapsed], 0..) |value, index| {
            if (value.cents != 0) first = @min(first, index);
        }
    }
    return .{ .first = first, .end = found.elapsed };
}

/// Steps from the root.
fn depthOf(context: *const Context, row: evolutions.Row) u8 {
    const chart = context.chart();
    var account = chart.get(row.account);
    var depth: u8 = 0;
    while (chart.parentOf(account)) |parent| : (depth += 1) account = parent;
    return depth;
}

fn isExpense(context: *const Context, row: evolutions.Row) bool {
    const chart = context.chart();
    return chart.rootOf(chart.get(row.account)).type == .expense;
}

/// The expense of each group, month by month, and the average of the expense.
// parameters: 5
fn groups(ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, window: Window) !void {
    var series: std.ArrayList(charts.Series) = .empty;
    var average: i64 = 0;
    for (found.rows) |row| {
        if (!isExpense(context, row)) continue;
        const depth = depthOf(context, row);
        if (depth == 0) average = window.average(row).cents;
        if (depth != 1) continue;
        const values = try context.scratch.alloc(i64, row.values.len);
        for (values, row.values) |*value, each| value.* = each.cents;
        const color = statements.colorOf(context, row.account);
        try series.append(context.scratch, .{ .name = context.name(row.account), .values = values, .color = color });
    }
    try cards.begin(ui, theme, .{ .name = "groups" }, .{});
    const label = try std.fmt.allocPrint(context.scratch, "Despesas por categoria (média {s})", .{try contexts.cents(context.scratch, average)});
    try texts.label(ui, theme, .{ .name = "label" }, label, .{ .kind = .caption, .width = .{ .grow = 1 } });
    try charts.stacked(ui, theme, .{ .name = "bars" }, &contexts.months, series.items, average);
    try cards.end(ui);
}

fn rowsOf(theme: *const themes.Theme, context: *Context, found: *const Report, window: Window) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;
    for (found.rows) |row| {
        const name = context.name(row.account);
        if (!context.matches(name)) continue;
        const depth = depthOf(context, row);
        const dot = if (depth == 1) statements.colorOf(context, row.account) else null;
        const cells = try cellsOf(theme, context, row, window);
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
    }
    return rows.items;
}

/// The months, the total and the average; the expense of a month gone by tinted against the average.
fn cellsOf(theme: *const themes.Theme, context: *Context, row: evolutions.Row, window: Window) ![]const grids.Cell {
    const tinted = isExpense(context, row) and depthOf(context, row) > 0;
    const average = window.average(row);
    const cells = try context.scratch.alloc(grids.Cell, titles.len);
    for (row.values, 0..) |value, index| {
        const tint = if (tinted and index >= window.first and index < window.end) tintOf(theme, value, average) else null;
        cells[index] = .{ .text = try context.amount(value), .tint = tint };
    }
    cells[12] = .{ .text = try context.amount(row.total) };
    cells[13] = .{ .text = try context.amount(average) };
    return cells;
}

/// More than 25% above the average is bad, more than 15% below is good; a month with nothing is neither.
pub fn tintOf(theme: *const themes.Theme, value: money.Money, average: money.Money) ?uis.Color {
    if (average.cents <= 0 or value.cents == 0) return null;
    if (value.cents * 100 > average.cents * 125) return theme.palette.negative_tint;
    if (value.cents * 100 < average.cents * 85) return theme.palette.positive_tint;
    return null;
}
