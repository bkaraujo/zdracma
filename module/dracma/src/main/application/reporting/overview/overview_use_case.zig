//! The functions of `reporting/overview`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/entries.zig");
const types = @import("application/reporting/overview/types.zig");
const Asked = types.Asked;
const Cell = types.Cell;
const Detail = types.Detail;
const Entry = types.Entry;
const Evolution = types.Evolution;
const Heat = types.Heat;
const Home = types.Home;
const Kind = types.Kind;
const Moved = types.Moved;
const OverviewUseCase = types.OverviewUseCase;
const Row = types.Row;
const Shown = types.Shown;
const Span = types.Span;
const Spec = types.Spec;
const Window = types.Window;
const texts = @import("commons/text.zig");
const date = @import("commons/time.zig").date;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const evolutions = @import("domain/reporting.zig").evolution;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Início: `span` months up to `today`'s.
pub fn home(self: OverviewUseCase, scratch: Allocator, today: date.Date, span: u16) Allocator.Error!Home {
    const flows = @import("domain/reporting.zig").cash_flow;
    const found = try flows.cashFlow(self.ledger, scratch, .{ .last = date.monthOf(today), .span = span });
    const months = try scratch.alloc(Moved, found.months.len);
    for (months, found.months, found.flows) |*slot, month, flow| {
        slot.* = .{ .month = month, .incoming = flow.incoming, .outgoing = flow.outgoing };
    }
    return .{ .months = months, .incoming = found.total.incoming, .outgoing = found.total.outgoing, .net = found.total.net() };
}

/// Evolução of a year: the rows whose name has the search, and the result.
pub fn evolution(self: OverviewUseCase, scratch: Allocator, spec: Spec) Allocator.Error!Evolution {
    const found = try reportOf(self.ledger, scratch, spec);
    const wanted = try texts.normalize(scratch, spec.search);
    const shown: Shown = .{ .wanted = wanted, .window = windowOf(self.ledger, found), .revenue = found.revenue, .all = spec.all };
    var rows: std.ArrayList(Row) = .empty;
    var roots: [2][12]Money = @splat(@splat(.zero));
    for (found.rows) |row| {
        const account = self.ledger.chart.get(row.account);
        const kind: Kind = if (account.type == .income) .income else .expense;
        if (account.parent == null) roots[@intFromEnum(kind)] = row.values[0..12].*;
        if (try listed(self, scratch, row, kind, shown)) |listed_row| try rows.append(scratch, listed_row);
    }
    var result: [12]Money = undefined;
    for (&result, roots[0], roots[1]) |*value, in, out| value.* = in.minus(out);
    const cells = cellsOf(result, .result, shown.window, found.revenue);

    const messages = @import("domain/shared.zig").messages;
    try rows.append(scratch, .{ .id = null, .name = messages.text("report.result"), .kind = .result, .color = 0, .cells = cells });
    return .{ .year = spec.year, .rows = rows.items };
}

/// The row of Receitas, or of an account right under Despesas (any account with `all`), when its name has the search.
fn listed(self: OverviewUseCase, scratch: Allocator, row: evolutions.Row, kind: Kind, shown: Shown) Allocator.Error!?Row {
    const account = self.ledger.chart.get(row.account);
    const wanted_depth: u8 = if (kind == .income) 0 else 1;
    const depth = depthOf(self.ledger, account);
    if (!shown.all and depth != wanted_depth) return null;
    const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
    const name = names.name(row.account);
    if (std.mem.indexOf(u8, try texts.normalize(scratch, name), shown.wanted) == null) return null;

    const records = @import("application/records.zig");
    const colors: records.RecordsUseCase = .{ .ledger = self.ledger };
    const color = if (kind == .expense and depth == wanted_depth) try colors.colorOf(scratch, row.account) else 0;
    var cells = cellsOf(row.values[0..12].*, kind, shown.window, shown.revenue);
    // Despesas itself has nothing of its own to be told from.
    if (depth == 0) for (&cells) |*cell| {
        cell.heat = .none;
    };
    return .{ .id = row.account, .name = name, .kind = kind, .color = color, .cells = cells, .depth = depth };
}

/// What a value of Evolução is made of; the result has no transactions of its own.
pub fn detail(self: OverviewUseCase, scratch: Allocator, asked: Asked, today: date.Date) Allocator.Error!Detail {
    const shown = try self.evolution(scratch, .{ .year = asked.year, .today = today, .planned = asked.planned, .all = asked.all });
    const column = @min(asked.column, 13);
    const row = rowOf(shown, asked.account);
    const span = try spanOf(self, scratch, asked, column, today);
    const found = try entriesOf(self.ledger, scratch, row.id, span, asked.planned);
    return .{ .title = try pathOf(self, scratch, row), .value = row.cells[column].value, .entries = found };
}

/// The months whose transactions make the value of `column`: its month, or the year; with `all`, the average is of
/// the months it was taken of (none when there is none).
fn spanOf(self: OverviewUseCase, scratch: Allocator, asked: Asked, column: u8, today: date.Date) Allocator.Error!?Span {
    if (column < 12) return .{ .first = column + 1, .last = column + 1, .year = asked.year };
    if (column == 12 or !asked.all) return .{ .first = 1, .last = 12, .year = asked.year };
    const window = windowOf(self.ledger, try reportOf(self.ledger, scratch, .{ .year = asked.year, .today = today }));
    if (window.end <= window.first) return null;
    return .{ .first = @intCast(window.first + 1), .last = @intCast(window.end), .year = asked.year };
}

/// "Despesas › Moradia", "Receitas", "Resultado".
fn pathOf(self: OverviewUseCase, scratch: Allocator, row: Row) Allocator.Error![]const u8 {
    const id = row.id orelse return row.name;
    const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
    return names.path(scratch, id);
}

/// What Início reads of the ledger: the transactions of the accounts of money in its months. Not the totals: a move
/// between two accounts of money counts as neither incoming nor outgoing, which only the transaction tells.
pub fn homePart(today: date.Date, span: u16) @import("application/ledger.zig").Part {
    const last = date.monthOf(today);
    return .{ .listed = .{ .money = .{ .first = date.first(date.plus(last, 1 - @as(i32, span))), .last = date.last(last) } } };
}

/// What Evolução and Patrimônio of `year` read of the ledger: the totals of it; with `account`, whose value is opened,
/// the transactions of it in the year too.
pub fn yearPart(year: u16, account: ?Id) @import("application/ledger.zig").Part {
    const months: date.Months = .ofYear(year);
    return .{ .totals = months, .listed = if (account) |id| .{ .account = .{ .id = id, .days = months.days() } } else .none };
}

/// The transactions of the row in the months of `span`; none for the result.
fn entriesOf(ledger: *const Ledger, scratch: Allocator, account: ?Id, span: ?Span, planned: bool) Allocator.Error![]const Entry {
    const id = account orelse return &.{};
    const months = span orelse return &.{};
    const range: date.Range = .{
        .first = date.first(.{ .year = months.year, .month = months.first }),
        .last = date.last(.{ .year = months.year, .month = months.last }),
    };

    const sums = @import("domain/reporting.zig").sums;
    return described(scratch, try sums.entries(ledger, scratch, .{ .account = id, .range = range, .planned = planned }));
}

/// The transactions as a report lists them: the day each counts and what it says, with the installment of a purchase in
/// installments ("Geladeira (3/10)").
pub fn described(scratch: Allocator, found: []const @import("domain/reporting.zig").sums.Entry) Allocator.Error![]const Entry {
    const result = try scratch.alloc(Entry, found.len);
    for (result, found) |*slot, entry| {
        const leg = entry.legs[0];
        const shown = entry.transaction.shown();
        const description = if (leg.installment) |installment|
            try std.fmt.allocPrint(scratch, "{s} ({d}/{d})", .{ shown, installment, entry.transaction.installments })
        else
            shown;
        const day = entry.transaction.effective(leg);
        slot.* = .{ .transaction = entry.transaction.id, .day = day, .description = description, .value = entry.value };
    }
    return result;
}

/// The row of `account`; the result when there is none such.
fn rowOf(shown: Evolution, account: ?Id) Row {
    const wanted = account orelse return shown.rows[shown.rows.len - 1];
    for (shown.rows) |row| {
        if (row.id) |id| if (ids.eql(id, wanted)) return row;
    }
    return shown.rows[shown.rows.len - 1];
}

// coverage: off
/// The year: twelve months are never refused.
fn reportOf(ledger: *const Ledger, scratch: Allocator, asked: Spec) Allocator.Error!evolutions.Evolution {
    const spec: evolutions.Spec = .{ .first = .{ .year = asked.year, .month = 1 }, .span = 12, .planned = asked.planned, .today = asked.today };
    return switch (try evolutions.evolution(ledger, scratch, spec)) {
        .done => |found| found,
        .refused => .{ .months = &.{}, .rows = &.{}, .elapsed = 0, .revenue = &.{} },
    };
}

fn windowOf(ledger: *const Ledger, found: evolutions.Evolution) Window {
    var first: usize = found.elapsed;
    for (found.rows) |row| {
        if (ledger.chart.get(row.account).parent != null) continue;
        for (row.values[0..found.elapsed], 0..) |value, index| {
            if (value.cents != 0) first = @min(first, index);
        }
    }
    return .{ .first = first, .end = found.elapsed };
}

/// The months, the total and the average; an expense month gone by tinted against the average, with its share of income.
fn cellsOf(values: [12]Money, kind: Kind, window: Window, revenue: []const Money) [14]Cell {
    var cells: [14]Cell = undefined;

    const windows = @import("application/reporting/overview/window.zig");
    const average = windows.average(window, values);
    var total: Money = .zero;
    for (values, 0..) |value, index| {
        total = total.plus(value);
        cells[index] = .{ .value = value };
        if (kind != .expense) continue;
        cells[index].share = shareOf(value, revenue[index]);
        if (index >= window.first and index < window.end) cells[index].heat = heatOf(value, average);
    }
    cells[12] = .{ .value = total };
    cells[13] = .{ .value = average };
    return cells;
}

fn shareOf(value: Money, income: Money) ?i64 {
    if (income.cents <= 0) return null;
    return value.shareOf(income);
}

/// More than 25% above the average is high, more than 15% below is low; a month with nothing is neither.
fn heatOf(value: Money, average: Money) Heat {
    if (average.cents <= 0 or value.cents == 0) return .none;
    // Wider than the cents: the greatest values, times 100, do not fit in them.
    const month = @as(i128, value.cents) * 100;
    if (month > @as(i128, average.cents) * 125) return .high;
    if (month < @as(i128, average.cents) * 85) return .low;
    return .none;
}

fn depthOf(ledger: *const Ledger, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (ledger.chart.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}
