// imports: 13
//! Evolução: income and expense month by month in the year of the top bar, only the table: every account in a grid
//! (the months share the width and scroll sideways when they don't fit) with its total and average, an expense month
//! well above its average tinted as bad and well below as good. The average is of the months gone by since the first
//! with any movement, so a book started mid-year is not averaged with empty months. A click on a value marks it and
//! opens the panel of detail at the right: the path of its account from the root, what the value is (the month, the
//! total or the average, how many transactions and how much) and the transactions behind it, with a scroll bar always
//! in sight. The panel closes with Fechar.
const std = @import("std");

const evolutions = @import("domain/reporting/evolution.zig");
const Report = evolutions.Evolution;
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const money = @import("domain/shared/money.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const memories = @import("infrastructure/ui/screens/form/memory.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const grids = @import("infrastructure/ui/widgets/grid.zig");
const lists = @import("infrastructure/ui/widgets/list.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.evolution";

const titles = contexts.months ++ [_][]const u8{ "Total", "Média" };

/// The report of the year, which reads the whole ledger: each event (a move of the pointer) draws a frame, so it is
/// kept until what it depends on changes.
const Computed = struct {
    arena: std.heap.ArenaAllocator,
    key: ?Key = null,
    report: Report = undefined,
};

/// What `Computed` depends on: the ledger read and its version, the year and the day (the months gone by).
const Key = struct { ledger: usize, book: u64, year: u16, today: date.Date };

pub const Evolution = struct {
    /// Scrolled to the end at first: the last months, the total and the average.
    scroll: grids.Scroll = .{ .left = 1 << 30 },
    /// The value whose memory is open.
    memory: ?Asked = null,
    lines: lists.Scroll = .{},
    computed: Computed,

    pub fn init(gpa: std.mem.Allocator) Evolution {
        return .{ .computed = .{ .arena = .init(gpa) } };
    }

    pub fn deinit(self: *Evolution) void {
        self.computed.arena.deinit();
    }

    pub fn build(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context) !void {
        const clock = @import("commons/clock.zig");
        var watch: clock.Stopwatch = .start();
        const found = try self.compute(context);
        const reported = watch.lap();
        const gap = ui.px(theme.space.large);
        const screen = try ui.open(.{ .name = "screen" }, .{ .axis = .row, .width = .{ .grow = 1 }, .height = .{ .grow = 1 }, .gap = gap });
        const window = windowOf(context, found);
        var accounts: std.ArrayList(ids.Id) = .empty;
        const rows = try rowsOf(theme, context, found, window, &accounts, self.memory);
        const listed = watch.lap();
        const spec: grids.Spec = .{ .head = "Conta", .titles = &titles };
        if (try grids.grid(ui, theme, .{ .name = "grid" }, &self.scroll, spec, rows)) |pick| {
            if (self.memory == null) self.keep(ui, screen.child("grid"), ui.px(memories.width) + gap, spec.cell_width);
            self.memory = .{ .account = accounts.items[pick.row], .column = pick.column };
            self.lines = .{};
        }
        const drawn = watch.lap();
        try self.detail(ui, theme, context, found, window);
        try ui.close();
        const shown = .{ reported, rows.len, listed, drawn };
        if (context.timed) watch.trace(module_name, "evolution: report in {d} us, {d} rows in {d} us, grid in {d} us, detail", shown);
    }

    /// The report as kept, or computed again when the ledger, the year or the day changed.
    fn compute(self: *Evolution, context: *const Context) !*const Report {
        const key: Key = .{
            .ledger = @intFromPtr(context.book.ledger()),
            .book = context.book.version,
            .year = context.period.year,
            .today = context.today,
        };
        const kept = &self.computed;
        if (kept.key) |old| {
            if (std.meta.eql(old, key)) return &kept.report;
        }
        kept.key = null;
        _ = kept.arena.reset(.retain_capacity);
        var lasting = context.*;
        lasting.scratch = kept.arena.allocator();
        kept.report = try reportOf(&lasting);
        kept.key = key;
        return &kept.report;
    }

    // coverage: off
    /// The panel takes `cut` pixels off the grid's right: scrolls the least so the value just clicked (under the
    /// pointer, `cell` logical pixels wide at most) stays in sight. The grid was there, and so was the pointer.
    fn keep(self: *Evolution, ui: *const Ui, grid: uis.Id, cut: i32, cell: i32) void {
        const rect = ui.rectOf(grid) orelse return;
        const pointer = ui.input.pointer orelse return;
        self.scroll.left +|= @max(pointer[0] + ui.px(cell) - (rect.x + rect.w - cut), 0);
    }

    /// The panel of the value asked, when one is.
    // parameters: 6
    fn detail(self: *Evolution, ui: *Ui, theme: *const themes.Theme, context: *Context, found: *const Report, window: Window) !void {
        const asked = self.memory orelse return;
        const row = rowOf(found, asked.account);
        const span = spanOf(window, asked.column);
        const first: date.YearMonth = .{ .year = context.period.year, .month = @as(u8, @intCast(span.first + 1)) };
        const entries = try memories.entriesOf(context, row.account, first, @intCast(@max(span.end -| span.first, 1)));
        if (try memories.begin(ui, theme, .{ .name = "detail" }, try pathOf(context, row.account), true)) self.memory = null;
        const caption = try captionOf(context, row, window, asked.column, entries.len);

        const texts = @import("infrastructure/ui/widgets/text.zig");
        try texts.label(ui, theme, .{ .name = "caption" }, caption, .{ .kind = .muted, .width = .{ .grow = 1 } });
        try memories.entries(ui, theme, context, entries, &self.lines);
        try memories.end(ui);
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

/// The months a value is of: its month, the year (the total) or the months of the average.
fn spanOf(window: Window, column: usize) Window {
    if (column < 12) return .{ .first = column, .end = column + 1 };
    if (column == 12) return .{ .first = 0, .end = 12 };
    return window;
}

/// The account from its root down ("Despesas › Moradia › Aluguel").
pub fn pathOf(context: *const Context, account: ids.Id) ![]const u8 {
    const chart = context.chart();
    var path: []const u8 = context.name(account);
    var found = chart.get(account);
    while (chart.parentOf(found)) |parent| : (found = parent) {
        path = try std.fmt.allocPrint(context.scratch, "{s} › {s}", .{ context.name(parent.id), path });
    }
    return path;
}

/// What the value is: "Ago/26 · 12 lançamentos · 5.999,10", "Total de 2026 · …" or "Média de 2026 · …".
// parameters: 5
pub fn captionOf(context: *const Context, row: evolutions.Row, window: Window, column: usize, count: usize) ![]const u8 {
    const scratch = context.scratch;
    const year = context.period.year;
    const what = switch (column) {
        0...11 => try contexts.short(scratch, .{ .year = year, .month = @as(u8, @intCast(column + 1)) }),
        12 => try std.fmt.allocPrint(scratch, "Total de {d}", .{year}),
        else => try std.fmt.allocPrint(scratch, "Média de {d}", .{year}),
    };
    const value = switch (column) {
        0...11 => row.values[column],
        12 => row.total,
        else => window.average(row),
    };
    const noun = if (count == 1) "lançamento" else "lançamentos";
    return std.fmt.allocPrint(scratch, "{s} · {d} {s} · {s}", .{ what, count, noun, try context.amount(value) });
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

/// The rows the search keeps; the account of each in `accounts`; the value `asked` marked as chosen.
// parameters: 6
fn rowsOf(
    theme: *const themes.Theme,
    context: *Context,
    found: *const Report,
    window: Window,
    accounts: *std.ArrayList(ids.Id),
    asked: ?Asked,
) ![]const grids.Row {
    var rows: std.ArrayList(grids.Row) = .empty;

    const statements = @import("infrastructure/ui/screens/form/statement.zig");
    for (found.rows) |row| {
        const name = context.name(row.account);
        if (!context.matches(name)) continue;
        try accounts.append(context.scratch, row.account);
        const depth = context.depth(row.account);
        const dot = if (depth == 1) statements.colorOf(context, row.account) else null;
        const cells = try cellsOf(theme, context, row, window, chosenOf(asked, row.account));
        try rows.append(context.scratch, .{ .name = name, .depth = depth, .strong = depth == 0, .dot = dot, .cells = cells });
    }
    return rows.items;
}

/// The column of the value asked when it is in the row of `account`.
fn chosenOf(asked: ?Asked, account: ids.Id) ?usize {
    const value = asked orelse return null;
    return if (ids.eql(value.account, account)) value.column else null;
}

/// The months, the total and the average; the expense of a month gone by tinted against the average, the value
/// `chosen` marked as chosen.
// parameters: 5
fn cellsOf(theme: *const themes.Theme, context: *Context, row: evolutions.Row, window: Window, chosen: ?usize) ![]const grids.Cell {
    const tinted = isExpense(context, row) and context.depth(row.account) > 0;
    const average = window.average(row);
    const cells = try context.scratch.alloc(grids.Cell, titles.len);
    for (row.values, 0..) |value, index| {
        const tint = if (tinted and index >= window.first and index < window.end) tintOf(theme, value, average) else null;
        cells[index] = .{ .text = try context.amount(value), .tint = tint };
    }
    cells[12] = .{ .text = try context.amount(row.total) };
    cells[13] = .{ .text = try context.amount(average) };
    if (chosen) |column| cells[column].tint = theme.palette.selection;
    return cells;
}

/// More than 25% above the average is bad, more than 15% below is good; a month with nothing is neither.
pub fn tintOf(theme: *const themes.Theme, value: money.Money, average: money.Money) ?uis.Color {
    if (average.cents <= 0 or value.cents == 0) return null;
    if (value.cents * 100 > average.cents * 125) return theme.palette.negative_tint;
    if (value.cents * 100 < average.cents * 85) return theme.palette.positive_tint;
    return null;
}
