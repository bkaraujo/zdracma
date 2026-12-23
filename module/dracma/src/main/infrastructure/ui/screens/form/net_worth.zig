// imports: 17
//! Patrimônio: what is owned and owed in the year of the top bar, only the realized. Ativo, passivo, patrimônio
//! líquido and how much it grew, at the end of the last month gone by; the net worth of each month in bars as wide as
//! the table under them; and the balance of every account month by month, with how much it changed in the year. At
//! the right, the panel of detail: what the assets are made of, or, after a click on a value of the table, its
//! memória de cálculo (the balance before, what raised and lowered it, and the transactions).
const std = @import("std");

const worths = @import("domain/reporting/net_worth.zig");
const Report = worths.NetWorth;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const Money = money.Money;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const kepts = @import("infrastructure/ui/screens/form/kept.zig");
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const statements = @import("infrastructure/ui/screens/form/statement.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const grids = @import("infrastructure/ui/widgets/grid.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

const titles = contexts.months ++ [_][]const u8{"Variação"};

const module_name: []const u8 = "dracma.infrastructure.ui.net_worth";

pub const NetWorth = struct {
    /// Scrolled to the end at first: the last months and the change.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is in the panel; none shows the make-up of the assets.
    memory: ?Asked = null,
    lines: lists.Scroll = .{},
    /// The report of the year, kept until the ledger, the year or the day changes.
    computed: kepts.Kept(Report),

    pub fn init(gpa: std.mem.Allocator) NetWorth {
        return .{ .computed = .init(gpa) };
    }

    pub fn deinit(self: *NetWorth) void {
        self.computed.deinit();
    }

    pub fn build(self: *NetWorth, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const clock = @import("commons/clock.zig");
        var watch: clock.Stopwatch = .start();
        const found = try self.computed.get(context, reportOf);
        const reported = watch.lap();
        const last = lastOf(context);
        const gap = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        _ = try ui.open(.{ .name = "main" }, .{ .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        try figures(ui, theme, context, found, last);
        try worth(ui, theme, context, found);
        const charted = watch.lap();
        var accounts: std.ArrayList(ids.Id) = .empty;
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        const rows = try rowsOf(context, found, &accounts);
        const listed = watch.lap();
        if (try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows)) |pick| {
            self.memory = .{ .account = accounts.items[pick.row], .column = pick.column };
            self.lines = .{};
        }
        const drawn = watch.lap();
        try ui.close();
        try self.detail(ui, theme, context, found, last);
        try ui.close();
        const shown = .{ reported, charted, rows.len, listed, drawn };
        const said = "net worth: report in {d} us, figures in {d} us, {d} rows in {d} us, grid in {d} us, detail";
        if (context.timed) watch.trace(module_name, said, shown);
    }

    // parameters: 6
    fn detail(self: *NetWorth, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, last: usize) !void {
        const asked = self.memory orelse return composition(ui, theme, context, found, last);
        const view = try viewOf(context, rowOf(found, asked.account), asked.column);
        if (try memories.panel(ui, theme, context, view, &self.lines)) self.memory = null;
    }
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ids.Id, column: usize };

// coverage: off
/// The row of `account`: the report lists every account it was asked of.
fn rowOf(found: *const Report, account: ids.Id) worths.Row {
    for (found.rows) |row| {
        if (ids.eql(row.account, account)) return row;
    }
    return found.rows[0];
}

/// A month: the balance before, what raised and lowered it, the balance after. The change: the year's ends.
fn viewOf(context: *const Context, row: worths.Row, column: usize) !memories.View {
    const scratch = context.scratch;
    const year = context.period.year;
    if (column < 12) {
        const month: date.YearMonth = .{ .year = year, .month = @intCast(column + 1) };
        const moved = row.months[column];
        const title = try std.fmt.allocPrint(scratch, "{s} · {s}", .{ context.name(row.account), try contexts.short(scratch, month) });
        const lines = try scratch.dupe(memories.Line, &.{
            .{ .label = "Saldo anterior", .value = try context.amount(moved.previous) },
            .{ .label = "+ Acréscimos", .value = try context.amount(moved.raised) },
            .{ .label = "− Reduções", .value = try context.amount(moved.amortized) },
            .{ .label = "= Saldo final", .value = try context.amount(moved.balance), .strong = true },
        });
        return .{ .title = title, .lines = lines, .entries = try memories.entriesOf(context, row.account, month, 1) };
    }
    const title = try std.fmt.allocPrint(scratch, "{s} · Variação de {d}", .{ context.name(row.account), year });
    const lines = try scratch.dupe(memories.Line, &.{
        .{ .label = try std.fmt.allocPrint(scratch, "Saldo em Dez/{d:0>2}", .{year % 100}), .value = try context.amount(row.months[11].balance) },
        .{ .label = try std.fmt.allocPrint(scratch, "− Saldo em Jan/{d:0>2}", .{year % 100}), .value = try context.amount(row.months[0].balance) },
        .{ .label = "= Variação", .value = try context.amount(row.variation), .strong = true },
    });
    return .{ .title = title, .lines = lines, .entries = try memories.entriesOf(context, row.account, .{ .year = year, .month = 1 }, 12) };
}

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
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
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
    try cards.begin(ui, theme, .{ .name = "worth" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, "Patrimônio líquido por mês", .{ .kind = .caption, .width = .{ .grow = 1 } });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, &contexts.months, values, null);
    try cards.end(ui);
}

/// The groups of the assets, each with its share, in the panel of detail.
// parameters: 5
fn composition(ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, last: usize) !void {
    const whole = side(context, found, false, last);
    _ = try memories.begin(ui, theme, .{ .name = "detail" }, "Composição do ativo", false);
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
    try memories.end(ui);
}

/// The rows the search keeps; the account of each in `accounts`.
fn rowsOf(context: *Context, found: *const Report, accounts: *std.ArrayList(ids.Id)) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;
    for (found.rows) |row| {
        const name = context.name(row.account);
        if (!context.matches(name)) continue;
        try accounts.append(context.scratch, row.account);
        const depth = context.depth(row.account);
        const cells = try context.scratch.alloc(grids.Cell, titles.len);
        for (row.months, 0..) |month, index| cells[index] = .{ .text = try context.amount(month.balance) };
        cells[12] = .{ .text = try context.amount(row.variation) };
        const dot = if (depth == 1) statements.colorOf(context, row.account) else null;
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
    }
    return rows.items;
}
