//! Use cases of Início and Evolução as the server computes them, so that a client only draws them. Início: the money that
//! came into and went out of the accounts of money (bank and cash) month by month up to today's. Evolução: Receitas,
//! each account right under Despesas and the result, month by month in a year, with the total and the average (of the
//! months gone by since the first with any movement), each expense month as a share of the month's income and tinted
//! against its average; and what a value is made of (its transactions). The results live in `scratch` and borrow from
//! the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const texts = @import("commons/text.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const evolutions = @import("domain/reporting/evolution.zig");
const Money = @import("domain/shared.zig").money.Money;
const date = @import("domain/shared.zig").date;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What came into the accounts of money in a month, and what went out of them.
pub const Moved = struct { month: date.YearMonth, incoming: Money, outgoing: Money };

/// Início: the months, the oldest first, and what came in and went out in all of them.
pub const Home = struct { months: []const Moved, incoming: Money, outgoing: Money, net: Money };

/// An expense month well above its average (25% more), or well below it (15% less).
pub const Heat = enum { none, high, low };

/// A value of Evolução; `share` is of the month's income, in hundredths of a percent, for an expense month with income.
pub const Cell = struct { value: Money, share: ?i64 = null, heat: Heat = .none };

/// Receitas, an account right under Despesas, or the result.
pub const Kind = enum { income, expense, result };

/// A line of the table of Evolução.
pub const Row = struct {
    /// None for the result.
    id: ?Id,
    name: []const u8,
    kind: Kind,
    /// Of a group right under Despesas, as Plano de contas numbers them; 0 for the others.
    color: u32,
    /// The twelve months, then the total and the average.
    cells: [14]Cell,
    /// Steps from the root; told with `Spec.all`.
    depth: u8 = 0,
};

/// Evolução of a year; the result is always the last row.
pub const Evolution = struct { year: u16, rows: []const Row };

/// Evolução of `year`, the months gone by as of `today`; with `planned`, the planned count too. With `all`, every account
/// of income and expense in the tree's order, as the desktop lists them; without it, Receitas and the accounts right
/// under Despesas, as the web does.
pub const Spec = struct { year: u16, today: date.Date, planned: bool = false, search: []const u8 = "", all: bool = false };

/// What a row needs to be listed: the search, the months of the average and the income of each month.
const Shown = struct { wanted: []const u8, window: Window, revenue: []const Money, all: bool };

/// Months of a year, both ends in.
const Span = struct { year: u16, first: u8, last: u8 };

/// A value of Evolução: its row (none for the result) and its column (0 to 11 a month, 12 the total, 13 the average).
/// With `all`, of any account, and the average lists only the months it is of.
pub const Asked = struct { year: u16, account: ?Id, column: u8, planned: bool, all: bool = false };

/// A transaction of a value: which one it is, the day it counts, what it says and how much of it is in the value.
pub const Entry = struct { transaction: Id, day: date.Date, description: []const u8, value: Money };

/// What a value is: the path of its account ("Despesas › Moradia"), the value, and its transactions, the latest first.
pub const Detail = struct { title: []const u8, value: Money, entries: []const Entry };

/// Reads `ledger` and changes nothing.
pub const OverviewUseCase = struct {
    ledger: *const Ledger,

    /// Início: `span` months up to `today`'s.
    pub fn home(self: OverviewUseCase, scratch: Allocator, today: date.Date, span: u16) Allocator.Error!Home {
        const flows = @import("domain/reporting/cash_flow.zig");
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
            if (try self.listed(scratch, row, kind, shown)) |listed_row| try rows.append(scratch, listed_row);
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

        const records = @import("application/usecases/records_use_case.zig");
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
        const span = try self.spanOf(scratch, asked, column, today);
        const found = try entriesOf(self.ledger, scratch, row.id, span, asked.planned);
        return .{ .title = try self.pathOf(scratch, row), .value = row.cells[column].value, .entries = found };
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
};

/// What Início reads of the ledger: the transactions of the accounts of money in its months. Not the totals: a move
/// between two accounts of money counts as neither incoming nor outgoing, which only the transaction tells.
pub fn homePart(today: date.Date, span: u16) @import("application/ports/shared_ledger.zig").Part {
    const last = date.monthOf(today);
    return .{ .listed = .{ .money = .{ .first = date.first(date.plus(last, 1 - @as(i32, span))), .last = date.last(last) } } };
}

/// What Evolução and Patrimônio of `year` read of the ledger: the totals of it; with `account`, whose value is opened,
/// the transactions of it in the year too.
pub fn yearPart(year: u16, account: ?Id) @import("application/ports/shared_ledger.zig").Part {
    const months: @import("application/ports/shared_ledger.zig").Months = .ofYear(year);
    return .{ .totals = months, .listed = if (account) |id| .{ .account = .{ .id = id, .days = months.days() } } else .none };
}

/// The transactions of the row in the months of `span`; none for the result.
fn entriesOf(ledger: *const Ledger, scratch: Allocator, account: ?Id, span: ?Span, planned: bool) Allocator.Error![]const Entry {
    const id = account orelse return &.{};
    const months = span orelse return &.{};

    const periods = @import("domain/ledger/period.zig");
    const range: periods.Range = .{
        .first = date.first(.{ .year = months.year, .month = months.first }),
        .last = date.last(.{ .year = months.year, .month = months.last }),
    };

    const sums = @import("domain/reporting/sums.zig");
    return described(scratch, try sums.entries(ledger, scratch, .{ .account = id, .range = range, .planned = planned }));
}

/// The transactions as a report lists them: the day each counts and what it says, with the installment of a purchase in
/// installments ("Geladeira (3/10)").
pub fn described(scratch: Allocator, found: []const @import("domain/reporting/sums.zig").Entry) Allocator.Error![]const Entry {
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

/// The months the average is of: from the first with any movement in a root to the last gone by.
const Window = struct {
    first: usize,
    end: usize,

    fn average(self: Window, values: [12]Money) Money {
        if (self.end <= self.first) return .zero;
        var total: Money = .zero;
        for (values[self.first..self.end]) |value| total = total.plus(value);
        return total.halfUp(@intCast(self.end - self.first));
    }
};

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
    const average = window.average(values);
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
