// imports: 12
//! Evolução: income and expense month by month in the year of the top bar, only the table: every account in a grid
//! (the months share the width and scroll sideways when they don't fit) with its total and average, an expense month
//! well above its average tinted as bad and well below as good. The average is of the months gone by since the first
//! with any movement, so a book started mid-year is not averaged with empty months. A click on a value opens its
//! memória de cálculo: the figures it comes from and the transactions behind it.
const std = @import("std");
const ids = @import("domain/id.zig");
const date = @import("domain/date.zig");
const money = @import("domain/money.zig");
const evolutions = @import("domain/report/evolution.zig");
const uis = @import("ui/ui.zig");
const themes = @import("ui/theme.zig");
const grids = @import("ui/widgets/grid.zig");
const lists = @import("ui/widgets/list.zig");
const contexts = @import("app/screens/context.zig");
const memories = @import("app/screens/memory.zig");
const Context = contexts.Context;
const Ui = uis.Ui;
const Report = evolutions.Evolution;

const titles = contexts.months ++ [_][]const u8{ "Total", "Média" };

pub const Evolution = struct {
    /// Scrolled to the end at first: the last months, the total and the average.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is open.
    memory: ?Asked = null,
    lines: lists.Scroll = .{},

    pub fn build(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const found = try reportOf(context);
        _ = try ui.open(.{ .name = "screen" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = ui.px(theme.space.large) });
        const window = windowOf(context, &found);
        var accounts: std.ArrayList(ids.Id) = .empty;
        const rows = try rowsOf(theme, context, &found, window, &accounts);
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        if (try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows)) |pick| {
            self.memory = .{ .account = accounts.items[pick.row], .column = pick.column };
            self.lines = .{};
        }
        try ui.close();
        const asked = self.memory orelse return;
        const view = try viewOf(context, rowOf(&found, asked.account), window, asked.column);
        if (try memories.dialog(ui, theme, context, view, &self.lines)) self.memory = null;
    }
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ids.Id, column: usize };

// coverage: off
/// The row of `account`: the report lists every account it was asked of.
fn rowOf(found: *const Report, account: ids.Id) evolutions.Row {
    for (found.rows) |row| {
        if (ids.eql(row.account, account)) return row;
    }
    return found.rows[0];
}

/// What a value is made of: a month, its transactions; the total, the months; the average, the months it is of.
fn viewOf(context: *const Context, row: evolutions.Row, window: Window, column: usize) !memories.View {
    const year: u16 = context.period.year;
    const name = context.name(row.account);
    if (column < 12) {
        const month: date.YearMonth = .{ .year = year, .month = @as(u8, @intCast(column + 1)) };
        const found = try memories.entriesOf(context, row.account, month, 1);
        const title = try std.fmt.allocPrint(context.scratch, "{s} · {s}", .{ name, try contexts.short(context.scratch, month) });
        const lines = try context.scratch.dupe(memories.Line, &.{
            .{ .label = "Lançamentos", .value = try std.fmt.allocPrint(context.scratch, "{d}", .{found.len}) },
            .{ .label = "Valor do mês", .value = try context.amount(row.values[column]), .strong = true },
        });
        return .{ .title = title, .lines = lines, .entries = found };
    }
    const span: Window = if (column == 12) .{ .first = 0, .end = 12 } else window;
    return spanOf(context, row, span, column == 12);
}

/// The months of `span`, one per line, then their sum (the total) or their average.
fn spanOf(context: *const Context, row: evolutions.Row, span: Window, total: bool) !memories.View {
    const scratch = context.scratch;
    var lines: std.ArrayList(memories.Line) = .empty;
    var sum: money.Money = .zero;
    for (span.first..span.end) |index| {
        const month: date.YearMonth = .{ .year = context.period.year, .month = @as(u8, @intCast(index + 1)) };
        try lines.append(scratch, .{ .label = try contexts.short(scratch, month), .value = try context.amount(row.values[index]) });
        sum = sum.plus(row.values[index]);
    }
    const kind = if (total) "Total" else "Média";
    const title = try std.fmt.allocPrint(scratch, "{s} · {s} de {d}", .{ context.name(row.account), kind, context.period.year });
    if (total) {
        try lines.append(scratch, .{ .label = "Total", .value = try context.amount(sum), .strong = true });
    } else {
        try lines.append(scratch, .{ .label = "Soma", .value = try context.amount(sum) });
        try lines.append(scratch, .{ .label = "Meses", .value = try std.fmt.allocPrint(scratch, "{d}", .{span.end -| span.first}) });
        try lines.append(scratch, .{ .label = "Média (soma ÷ meses)", .value = try context.amount(span.average(row)), .strong = true });
    }
    const first: date.YearMonth = .{ .year = context.period.year, .month = @as(u8, @intCast(span.first + 1)) };
    const found = try memories.entriesOf(context, row.account, first, @intCast(@max(span.end -| span.first, 1)));
    return .{ .title = title, .lines = lines.items, .entries = found };
}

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
        if (context.depth(row.account) != 0) continue;
        for (row.values[0..found.elapsed], 0..) |value, index| {
            if (value.cents != 0) first = @min(first, index);
        }
    }
    return .{ .first = first, .end = found.elapsed };
}

fn isExpense(context: *const Context, row: evolutions.Row) bool {
    const chart = context.chart();
    return chart.rootOf(chart.get(row.account)).type == .expense;
}

/// The rows the search keeps; the account of each in `accounts`.
// parameters: 5
fn rowsOf(theme: *const themes.Theme, context: *Context, found: *const Report, window: Window, accounts: *std.ArrayList(ids.Id)) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;

    const statements = @import("app/screens/statement.zig");
    for (found.rows) |row| {
        const name = context.name(row.account);
        if (!context.matches(name)) continue;
        try accounts.append(context.scratch, row.account);
        const depth = context.depth(row.account);
        const dot = if (depth == 1) statements.colorOf(context, row.account) else null;
        const cells = try cellsOf(theme, context, row, window);
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
    }
    return rows.items;
}

/// The months, the total and the average; the expense of a month gone by tinted against the average.
fn cellsOf(theme: *const themes.Theme, context: *Context, row: evolutions.Row, window: Window) ![]const grids.Cell {
    const tinted = isExpense(context, row) and context.depth(row.account) > 0;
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
