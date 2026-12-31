// imports: 17
//! Patrimônio: what is owned and owed in the year of the top bar, only the realized. Ativo, passivo, patrimônio
//! líquido and how much it grew, at the end of the last month gone by; the net worth of each month in bars as wide as
//! the table under them; and the balance of every account month by month, with how much it changed in the year. At
//! the right, the panel of detail: what the assets are made of, or, after a click on a value of the table, its
//! memória de cálculo (the balance before, what raised and lowered it, and the transactions).
const std = @import("std");

const worth_use_case = @import("application/usecases/worth_use_case.zig");
const Report = worth_use_case.NetWorth;
const ids = @import("domain/shared.zig").id;
const messages = @import("domain/shared.zig").messages;
const money = @import("domain/shared.zig").money;
const Money = money.Money;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const reporteds = @import("infrastructure/ui/screens/form/reported.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const cards = @import("infrastructure/ui/widgets/card.zig");
const grids = @import("infrastructure/ui/widgets/grid.zig");
const texts = @import("infrastructure/ui/widgets/text.zig");

/// The columns of figures of the table: the twelve months, then the change in the year.
const titles = contexts.months ++ [_][]const u8{messages.text("networth.variation")};

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.ui.screens.form";

/// The state of the screen: its reports, the groups closed in the table and the value whose memory is open.
pub const NetWorth = struct {
    /// Scrolled to the end at first: the last months and the change.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is in the panel; none shows the make-up of the assets.
    memory: ?Asked = null,
    listed: memories.Listed,
    /// The report of the year, and the value whose memory is open.
    report: reporteds.Reported,
    value: reporteds.Reported,
    /// The groups closed in the table.
    folding: grids.Folding,

    pub fn init(gpa: std.mem.Allocator) NetWorth {
        return .{ .listed = .init(gpa), .report = .init(gpa), .value = .init(gpa), .folding = .init(gpa) };
    }

    pub fn deinit(self: *NetWorth) void {
        self.report.deinit();
        self.value.deinit();
        self.folding.deinit();
        self.listed.deinit();
    }

    pub fn build(self: *NetWorth, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const time = @import("commons/time.zig");
        var watch: time.clock.Stopwatch = .start();
        const found = try self.report.get(context, .{ .net_worth = .{ .year = context.period.year, .today = context.today } });
        const reported = watch.lap();
        const gap = ui.px(theme.space.large);
        _ = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        const report = switch (found) {
            .ready => |ready| &ready.net_worth,
            else => {
                try reporteds.placeholder(ui, theme, found);
                return ui.close();
            },
        };
        _ = try ui.open(.{ .name = "main" }, .{ .width = .{ .grow = 63 }, .height = .{ .grow = 1 }, .gap = gap });
        try figures(ui, theme, context, report);
        try worth(ui, theme, context, report);
        const charted = watch.lap();
        var accounts: std.ArrayList(ids.Id) = .empty;
        var toggled: ?usize = null;
        const head = messages.text("widgets.column.account");
        const spec: grids.Spec = .{ .head = head, .titles = &titles, .toggled = &toggled };
        var found_rows = try rowsOf(context, report, &accounts);
        self.folding.fold(&found_rows, &accounts, context.search.len > 0);
        const rows = found_rows.items;
        const listed = watch.lap();
        if (try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows)) |pick| {
            self.memory = .{ .account = accounts.items[pick.row], .column = pick.column };
            self.listed.scroll = .{};
        }
        if (toggled) |row| try self.folding.flip(accounts.items[row]);
        const drawn = watch.lap();
        try ui.close();
        try self.detail(ui, theme, context, report);
        try ui.close();
        const shown = .{ reported, charted, rows.len, listed, drawn };
        const said = "net worth: report in {d} us, figures in {d} us, {d} rows in {d} us, grid in {d} us, detail";
        if (context.timed) watch.trace(module_name, said, shown);
    }

    fn detail(self: *NetWorth, ui: *Ui, theme: *const themes.Theme, context: *Context, report: *const Report) !void {
        const asked = self.memory orelse return composition(ui, theme, context, report);
        const found = try self.value.get(context, .{ .memory = .{
            .year = context.period.year,
            .today = context.today,
            .account = asked.account,
            .column = @intCast(asked.column),
        } });
        switch (found) {
            .ready => |ready| {
                const view = try viewOf(context, &ready.memory);
                if (try memories.panel(ui, theme, context, view, &self.listed)) self.memory = null;
            },
            else => {
                if (try memories.begin(ui, theme, .{ .name = "detail" }, nameOf(report, asked.account), true)) self.memory = null;
                try reporteds.placeholder(ui, theme, found);
                try memories.end(ui);
            },
        }
    }
};

/// A value of the grid: the account of its row and its column.
pub const Asked = struct { account: ids.Id, column: usize };

/// The name of the row of `account`; empty when the report no longer lists it.
fn nameOf(report: *const Report, account: ids.Id) []const u8 {
    for (report.rows) |row| {
        if (row.id) |id| if (ids.eql(id, account)) return row.name;
    }
    return "";
}

/// The memória de cálculo with its figures written.
fn viewOf(context: *const Context, memory: *const worth_use_case.Memory) !memories.View {
    const lines = try context.scratch.alloc(memories.Line, memory.lines.len);
    for (lines, memory.lines) |*line, each| {
        line.* = .{ .label = each.label, .value = try context.amount(each.value), .strong = each.strong };
    }
    return .{ .title = memory.title, .lines = lines, .entries = memory.entries };
}

fn figures(ui: *Ui, theme: *const themes.Theme, context: *Context, report: *const Report) !void {
    const p = theme.palette;
    _ = try ui.open(.{ .name = "figures" }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .stretch, .gap = ui.px(theme.space.large) });
    try cards.stat(ui, theme, .{ .name = "assets" }, .{ .label = messages.text("networth.assets"), .value = try context.amount(report.assets) });
    try cards.stat(ui, theme, .{ .name = "debts" }, .{
        .label = messages.text("networth.liabilities"),
        .value = try context.amount(report.liabilities.negated()),
    });
    try cards.stat(ui, theme, .{ .name = "worth" }, .{
        .label = messages.text("networth.worth"),
        .value = try context.amount(report.worth[report.last]),
    });
    // With nothing before the year, a share of it means nothing.
    const note = if (report.growth) |growth| try contexts.share(context.scratch, growth) else "";
    const color = if (report.grown.cents < 0) p.negative else p.positive;
    const figure: cards.Stat = .{
        .label = messages.text("networth.growth"),
        .value = try context.amount(report.grown),
        .color = color,
        .note = note,
    };
    try cards.stat(ui, theme, .{ .name = "grown" }, figure);
    try ui.close();
}

/// The net worth at the end of each month.
fn worth(ui: *Ui, theme: *const themes.Theme, context: *Context, report: *const Report) !void {
    const values = try context.scratch.alloc(i64, report.worth.len);
    for (values, report.worth) |*value, each| value.* = each.cents;
    try cards.begin(ui, theme, .{ .name = "worth" }, .{});
    try texts.label(ui, theme, .{ .name = "label" }, messages.text("networth.worth.monthly"), .{ .kind = .caption, .width = .{ .grow = 1 } });

    const charts = @import("infrastructure/ui/widgets/chart.zig");
    try charts.bars(ui, theme, .{ .name = "bars" }, &contexts.months, values, null);
    try cards.end(ui);
}

/// The groups of the assets, each with its share, in the panel of detail.
fn composition(ui: *Ui, theme: *const themes.Theme, context: *Context, report: *const Report) !void {
    _ = try memories.begin(ui, theme, .{ .name = "detail" }, messages.text("networth.composition"), false);
    for (report.parts, 0..) |part, index| {
        _ = try ui.open(.{ .index = index }, .{ .axis = .row, .width = .{ .grow = 1 }, .cross = .center, .gap = ui.px(theme.space.medium) });
        try texts.label(ui, theme, .{ .name = "name" }, part.name, .{ .width = .{ .grow = 1 } });
        try texts.label(ui, theme, .{ .name = "share" }, try contexts.share(context.scratch, part.share), .{ .kind = .muted });
        try texts.label(ui, theme, .{ .name = "value" }, try context.amount(part.balance), .{ .kind = .strong });
        try ui.close();
    }
    try memories.end(ui);
}

/// The rows of the accounts that have the search, the net worth left out, a debt as it is owed; the account of each in
/// `accounts`.
fn rowsOf(context: *Context, report: *const Report, accounts: *std.ArrayList(ids.Id)) !std.ArrayList(grids.Row) {
    var rows: std.ArrayList(grids.Row) = .empty;
    for (report.rows) |row| {
        const account = row.id orelse continue;
        if (!context.matches(row.name)) continue;
        try accounts.append(context.scratch, account);
        const cells = try context.scratch.alloc(grids.Cell, titles.len);
        for (row.balances, 0..) |balance, index| cells[index] = .{ .text = try context.amount(owed(row, balance)) };
        cells[12] = .{ .text = try context.amount(owed(row, row.variation)) };
        try rows.append(context.scratch, .{ .name = row.name, .depth = row.depth, .strong = row.depth == 0, .cells = cells });
    }
    return rows;
}

/// The report has a debt as it adds to the net worth, below zero; the table shows what is owed.
fn owed(row: worth_use_case.Row, value: Money) Money {
    return if (row.liability) value.negated() else value;
}
