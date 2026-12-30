//! Patrimônio as the server computes it, so that a client only draws it: what is owned and owed in a year, only the
//! realized, every value as it adds to the net worth (a debt is negative). The balance of each account of Ativo and
//! Passivo at the end of each month, with how much it changed in the year; the net worth of each month; the figures at
//! the end of the last month gone by (that of today in its year, December in a year gone by, January in one to come)
//! and what the assets are made of then; and the memória de cálculo of a value (the balance before, what raised and
//! lowered it, and the transactions). The results live in `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const overview = @import("application/usecases/overview_use_case.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const worths = @import("domain/reporting/net_worth.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const messages = @import("domain/shared/messages.zig");
const Money = @import("domain/shared/money.zig").Money;

/// A root (Ativo or Passivo), an account under one, or the net worth.
pub const Kind = enum { group, account, total };

/// A line of the table of Patrimônio.
pub const Row = struct {
    /// None for the net worth.
    id: ?Id,
    name: []const u8,
    depth: u8,
    kind: Kind,
    /// 1 and up for the accounts right under Ativo, which the screen tells apart by color; 0 for the others.
    color: u32,
    balances: [12]Money,
    /// From the balance of January to that of December.
    variation: Money,
    /// Of Passivo: the balances add to the net worth, so a debt is negative.
    liability: bool = false,
};

/// A part of the assets at the end of the month of the figures; `share` in hundredths of a percent.
pub const Part = struct { name: []const u8, color: u32, balance: Money, share: i64 };

/// Patrimônio of a year. Only `rows` follows the search; the figures count every account.
pub const NetWorth = struct {
    year: u16,
    /// The month of the figures, 0 to 11.
    last: u8,
    /// In the tree's order, the ones that have the search and their groups; the net worth last.
    rows: []const Row,
    /// At the end of each month.
    worth: [12]Money,
    assets: Money,
    /// What the assets changed since the year began.
    assets_change: Money,
    liabilities: Money,
    /// What the net worth changed in the month of the figures.
    month_change: Money,
    /// Before the year, and what it grew since; `growth` in hundredths of a percent of it (none without it).
    previous: Money,
    grown: Money,
    growth: ?i64,
    parts: []const Part,
};

/// A value of the table: its row (none for the net worth) and its column (0 to 11 a month, 12 the change). With `plain`,
/// as the desktop shows it: a debt as it is owed, the months named "Ago/26" and each entry with its installment.
pub const Asked = struct { year: u16, account: ?Id, column: u8, plain: bool = false };

/// A line of the memória de cálculo; `strong` marks the one the others lead to.
pub const Line = struct { label: []const u8, value: Money, strong: bool = false };

/// The memória de cálculo of a value: how it is reached, and its transactions (none for the net worth).
pub const Memory = struct { title: []const u8, lines: []const Line, entries: []const overview.Entry };

/// Reads `ledger` and changes nothing.
pub const WorthUseCase = struct {
    ledger: *const Ledger,

    pub fn netWorth(self: WorthUseCase, scratch: Allocator, year: u16, today: date.Date, search: []const u8) Allocator.Error!NetWorth {
        const found = try reportOf(self.ledger, scratch, year);
        const last: u8 = @intCast(std.math.clamp(date.until(.{ .year = year, .month = 1 }, date.monthOf(today)), 0, 11));
        const accounts = try scratch.alloc(Id, found.rows.len);
        for (accounts, found.rows) |*slot, row| slot.* = row.account;

        const records = @import("application/usecases/records_use_case.zig");
        const colors: records.RecordsUseCase = .{ .ledger = self.ledger };
        const shown = try colors.shownOf(scratch, accounts, search);
        var result: NetWorth = .{
            .year = year, .last = last, .rows = &.{}, .worth = found.worth[0..12].*, .assets = .zero, .assets_change = .zero,
            .liabilities = .zero, .month_change = .zero, .previous = found.previous, .grown = .zero, .growth = null, .parts = &.{},
        };
        var rows: std.ArrayList(Row) = .empty;
        var parts: std.ArrayList(Part) = .empty;
        var colored: u32 = 0;
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        for (found.rows) |row| {
            const account = self.ledger.chart.get(row.account);
            const depth = depthOf(self.ledger, account);
            const balances = balancesOf(row);
            const color = if (!row.liability and depth == 1) blk: {
                colored += 1;
                break :blk colored;
            } else 0;
            if (depth == 0) self.settle(&result, row, balances);
            if (color > 0) try parts.append(scratch, .{ .name = account.name, .color = color, .balance = balances[last], .share = 0 });
            if (!shown.contains(row.account)) continue;
            try rows.append(scratch, .{
                .id = row.account,
                .name = names.name(row.account),
                .depth = depth,
                .kind = if (depth == 0) .group else .account,
                .color = color,
                .balances = balances,
                .variation = balances[11].minus(balances[0]),
                .liability = row.liability,
            });
        }
        for (parts.items) |*part| part.share = part.balance.shareOf(result.assets);
        const variation = result.worth[11].minus(result.worth[0]);
        const total_row: Row = .{
            .id = null, .name = messages.text("report.net_worth"), .depth = 0, .kind = .total, .color = 0,
            .balances = result.worth, .variation = variation,
        };
        try rows.append(scratch, total_row);
        const before = if (last == 0) found.previous else result.worth[last - 1];
        result.month_change = result.worth[last].minus(before);
        result.grown = result.worth[last].minus(found.previous);
        result.growth = if (found.previous.cents == 0) null else result.grown.shareOf(.of(@intCast(@abs(found.previous.cents))));
        result.rows = rows.items;
        result.parts = parts.items;
        return result;
    }

    /// The figures of a root, at the end of the month of the figures.
    fn settle(self: WorthUseCase, result: *NetWorth, row: worths.Row, balances: [12]Money) void {
        _ = self;
        if (row.liability) {
            result.liabilities = result.liabilities.plus(balances[result.last]);
            return;
        }
        result.assets = result.assets.plus(balances[result.last]);
        result.assets_change = result.assets_change.plus(balances[result.last].minus(row.months[0].previous));
    }

    /// The memória de cálculo of a value.
    pub fn memory(self: WorthUseCase, scratch: Allocator, asked: Asked) Allocator.Error!Memory {
        const found = try reportOf(self.ledger, scratch, asked.year);
        const column = @min(asked.column, 12);
        const when = if (column < 12)
            try monthText(scratch, .{ .year = asked.year, .month = column + 1 })
        else
            try variationOf(scratch, asked.year);
        const row = rowOf(found, asked.account) orelse return self.total(scratch, found, column, when);
        if (asked.plain) return self.plain(scratch, row, asked.year, column);
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        const title = try std.fmt.allocPrint(scratch, "{s} · {s}", .{ names.name(row.account), when });
        const first: u8 = if (column < 12) column + 1 else 1;
        const last: u8 = if (column < 12) column + 1 else 12;
        const range: periods.Range = .{
            .first = date.first(.{ .year = asked.year, .month = first }),
            .last = date.last(.{ .year = asked.year, .month = last }),
        };
        const listed = try entriesOf(self.ledger, scratch, row.account, range);
        const balances = balancesOf(row);
        if (column == 12) {
            return .{ .title = title, .entries = listed, .lines = try scratch.dupe(Line, &.{
                .{ .label = try balanceOf(scratch, "report.memory.balance_at", short[11], asked.year), .value = balances[11] },
                .{ .label = try balanceOf(scratch, "report.memory.balance_from", short[0], asked.year), .value = balances[0] },
                .{ .label = messages.text("report.memory.variation"), .value = balances[11].minus(balances[0]), .strong = true },
            }) };
        }
        const month = row.months[column];
        const plus = if (row.liability) month.amortized else month.raised;
        const minus = if (row.liability) month.raised else month.amortized;
        return .{ .title = title, .entries = listed, .lines = try scratch.dupe(Line, &.{
            .{ .label = messages.text("report.memory.previous"), .value = signed(row, month.previous) },
            .{ .label = messages.text("report.memory.raised"), .value = plus },
            .{ .label = messages.text("report.memory.lowered"), .value = minus },
            .{ .label = messages.text("report.memory.final"), .value = balances[column], .strong = true },
        }) };
    }

    /// The memória de cálculo as the desktop shows it: a month is the balance before, what raised and lowered it and the
    /// balance after, as they are (a debt is what is owed); the change is the year's ends.
    fn plain(self: WorthUseCase, scratch: Allocator, row: worths.Row, year: u16, column: u8) Allocator.Error!Memory {
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        const when = if (column < 12)
            try monthYear(scratch, capitals[column], year)
        else
            try variationOf(scratch, year);
        const title = try std.fmt.allocPrint(scratch, "{s} · {s}", .{ names.name(row.account), when });
        const first: u8 = if (column < 12) column + 1 else 1;
        const last: u8 = if (column < 12) column + 1 else 12;
        const range: periods.Range = .{ .first = date.first(.{ .year = year, .month = first }), .last = date.last(.{ .year = year, .month = last }) };
        const sums = @import("domain/reporting/sums.zig");
        const listed = try overview.described(scratch, try sums.entries(self.ledger, scratch, .{ .account = row.account, .range = range }));
        if (column == 12) {
            return .{ .title = title, .entries = listed, .lines = try scratch.dupe(Line, &.{
                .{ .label = try balanceOf(scratch, "report.memory.balance_at", capitals[11], year), .value = row.months[11].balance },
                .{ .label = try balanceOf(scratch, "report.memory.balance_from", capitals[0], year), .value = row.months[0].balance },
                .{ .label = messages.text("report.memory.variation"), .value = row.variation, .strong = true },
            }) };
        }
        const month = row.months[column];
        return .{ .title = title, .entries = listed, .lines = try scratch.dupe(Line, &.{
            .{ .label = messages.text("report.memory.previous"), .value = month.previous },
            .{ .label = messages.text("report.memory.raised"), .value = month.raised },
            .{ .label = messages.text("report.memory.lowered"), .value = month.amortized },
            .{ .label = messages.text("report.memory.final"), .value = month.balance, .strong = true },
        }) };
    }

    /// The net worth: Ativo and Passivo at the end of the month (or the change in the year), with no transactions of
    /// its own.
    fn total(self: WorthUseCase, scratch: Allocator, found: worths.NetWorth, column: u8, when: []const u8) Allocator.Error!Memory {
        var assets: Money = .zero;
        var liabilities: Money = .zero;
        for (found.rows) |row| {
            if (self.ledger.chart.get(row.account).parent != null) continue;
            const balances = balancesOf(row);
            const value = if (column < 12) balances[column] else balances[11].minus(balances[0]);
            if (row.liability) liabilities = liabilities.plus(value) else assets = assets.plus(value);
        }
        const title = try std.fmt.allocPrint(scratch, "{s} · {s}", .{ messages.text("report.net_worth"), when });
        return .{ .title = title, .entries = &.{}, .lines = try scratch.dupe(Line, &.{
            .{ .label = messages.text("report.root.asset"), .value = assets },
            .{ .label = messages.text("report.memory.liabilities"), .value = liabilities },
            .{ .label = messages.text("report.memory.net_worth"), .value = assets.plus(liabilities), .strong = true },
        }) };
    }
};

// coverage: off
/// The year: twelve months are never refused.
fn reportOf(ledger: *const Ledger, scratch: Allocator, year: u16) Allocator.Error!worths.NetWorth {
    return switch (try worths.netWorth(ledger, scratch, .{ .year = year, .month = 1 }, 12)) {
        .done => |found| found,
        .refused => .{ .months = &.{}, .rows = &.{}, .previous = .zero, .worth = &.{} },
    };
}

fn rowOf(found: worths.NetWorth, account: ?Id) ?worths.Row {
    const wanted = account orelse return null;
    for (found.rows) |row| {
        if (ids.eql(row.account, wanted)) return row;
    }
    return null;
}

fn signed(row: worths.Row, value: Money) Money {
    return if (row.liability) value.negated() else value;
}

/// The balance at the end of each month, as it adds to the net worth.
fn balancesOf(row: worths.Row) [12]Money {
    var result: [12]Money = undefined;
    for (&result, row.months[0..12]) |*slot, month| slot.* = signed(row, month.balance);
    return result;
}

fn entriesOf(ledger: *const Ledger, scratch: Allocator, account: Id, range: periods.Range) Allocator.Error![]const overview.Entry {
    const sums = @import("domain/reporting/sums.zig");
    const found = try sums.entries(ledger, scratch, .{ .account = account, .range = range });
    const result = try scratch.alloc(overview.Entry, found.len);
    for (result, found) |*slot, entry| {
        const day = entry.transaction.effective(entry.legs[0]);
        slot.* = .{ .transaction = entry.transaction.id, .day = day, .description = entry.transaction.shown(), .value = entry.value };
    }
    return result;
}

fn depthOf(ledger: *const Ledger, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (ledger.chart.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}

/// "jan" to "dez".
const short = block: {
    var names: [12][]const u8 = undefined;
    for (&names, 1..) |*name, month| {
        name.* = std.mem.trimEnd(u8, messages.text(std.fmt.comptimePrint("format.month.short.{d}", .{month})), ".");
    }
    const result = names;
    break :block result;
};

/// "Jan" to "Dez".
const capitals = block: {
    var names: [12][]const u8 = undefined;
    for (&names, short) |*name, lower| name.* = .{std.ascii.toUpper(lower[0])} ++ lower[1..];
    const result = names;
    break :block result;
};

/// "dez/26".
fn monthText(scratch: Allocator, month: date.YearMonth) Allocator.Error![]const u8 {
    return monthYear(scratch, short[month.month - 1], month.year);
}

fn monthYear(scratch: Allocator, name: []const u8, year: u16) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(scratch, "{s}/{d:0>2}", .{ name, year % 100 });
}

/// "Variação de 2026".
fn variationOf(scratch: Allocator, year: u16) Allocator.Error![]const u8 {
    return messages.fill(scratch, "report.variation_of", &.{.{ .name = "year", .value = .{ .plain = year } }});
}

/// "Saldo em dez/26", with the text of `key`.
fn balanceOf(scratch: Allocator, comptime key: []const u8, month: []const u8, year: u16) Allocator.Error![]const u8 {
    const named = try monthYear(scratch, month, year);
    return messages.fill(scratch, key, &.{.{ .name = "month", .value = .{ .text = named } }});
}
