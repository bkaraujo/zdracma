//! The messages of the screens the server computes (Extrato, Parcelamentos and Lançar), in Protocol Buffers
//! (`commons/protobuf.zig`): what a screen shows comes ready from the server, and the client only draws it. Ids travel as
//! their 16 bytes, money as cents, a day as days since 1970-01-01. Every default is the zero of its type, as the wire
//! leaves it out.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const statements = @import("domain/ledger/statement.zig");
const date = @import("domain/shared/date.zig");

const Id = [16]u8;

/// The group of an account of the Extrato: Banco (and dinheiro), Cartão de crédito, Corretora.
pub const Group = enum(u32) { bank = 0, credit = 1, broker = 2 };

/// What the Extrato counts: the realized, all, or the planned.
pub const Show = enum(u32) { both = 0, realized = 1, planned = 2 };

pub const StatementAccount = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    group: Group = .bank,
    checked: bool = false,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .group = 3, .checked = 4 };
};

/// Saldo inicial, entradas, saídas (negative) and saldo final.
pub const Figures = struct {
    opening: i64 = 0,
    increases: i64 = 0,
    decreases: i64 = 0,
    closing: i64 = 0,
    pub const protobuf = .{ .opening = .{ 1, .sint }, .increases = .{ 2, .sint }, .decreases = .{ 3, .sint }, .closing = .{ 4, .sint } };
};

pub const Line = struct {
    transaction: Id = @splat(0),
    day: i32 = 0,
    accounts: []const u8 = "",
    path: []const u8 = "",
    name: []const u8 = "",
    value: i64 = 0,
    planned: bool = false,
    /// 0 when it is no purchase in installments.
    number: u32 = 0,
    count: u32 = 0,
    /// What the legs of the month move, shown when `value` is 0.
    gross: i64 = 0,
    pub const protobuf = .{
        .transaction = 1, .day = .{ 2, .sint }, .accounts = .{ 3, .string }, .path = .{ 4, .string }, .name = .{ 5, .string },
        .value = .{ 6, .sint }, .planned = 7, .number = 8, .count = 9, .gross = .{ 10, .sint },
    };
};

/// The Extrato of a month: no figures when no account is checked.
pub const Statement = struct {
    accounts: []const StatementAccount = &.{},
    figures: ?Figures = null,
    lines: []const Line = &.{},
    pub const protobuf = .{ .accounts = 1, .figures = 2, .lines = 3 };
};

pub const Month = struct {
    year: u32 = 0,
    month: u32 = 0,
    pub const protobuf = .{ .year = 1, .month = 2 };

    fn of(month: date.YearMonth) Month {
        return .{ .year = month.year, .month = month.month };
    }
};

/// A purchase in installments seen from a month; `progress` in hundredths of a percent (3000 is 30,00%).
pub const Purchase = struct {
    transaction: Id = @splat(0),
    name: []const u8 = "",
    card: []const u8 = "",
    number: u32 = 0,
    count: u32 = 0,
    value: i64 = 0,
    remaining: i64 = 0,
    progress: u32 = 0,
    total: i64 = 0,
    first: ?Month = null,
    last: ?Month = null,
    due: i32 = 0,
    pub const protobuf = .{
        .transaction = 1, .name = .{ 2, .string }, .card = .{ 3, .string }, .number = 4, .count = 5, .value = .{ 6, .sint },
        .remaining = .{ 7, .sint }, .progress = 8, .total = .{ 9, .sint }, .first = 10, .last = 11, .due = .{ 12, .sint },
    };
};

/// What a card takes in the month: how many installments, how many end in it, and the last day one is due.
pub const CardTotal = struct {
    card: []const u8 = "",
    total: i64 = 0,
    count: u32 = 0,
    ending: u32 = 0,
    due: i32 = 0,
    pub const protobuf = .{ .card = .{ 1, .string }, .total = .{ 2, .sint }, .count = 3, .ending = 4, .due = .{ 5, .sint } };
};

/// The sums of the purchases shown.
pub const Sums = struct {
    value: i64 = 0,
    total: i64 = 0,
    remaining: i64 = 0,
    pub const protobuf = .{ .value = .{ 1, .sint }, .total = .{ 2, .sint }, .remaining = .{ 3, .sint } };
};

pub const MonthTotal = struct {
    year: u32 = 0,
    month: u32 = 0,
    total: i64 = 0,
    pub const protobuf = .{ .year = 1, .month = 2, .total = .{ 3, .sint } };
};

/// Parcelamentos of a month: its totals, by card, the months ahead (the month first) and the purchases.
pub const Installments = struct {
    total: i64 = 0,
    remaining: i64 = 0,
    cards: []const CardTotal = &.{},
    months: []const MonthTotal = &.{},
    purchases: []const Purchase = &.{},
    /// The purchases with an installment in the month.
    count: u32 = 0,
    /// The month of the last installment left; none when none is.
    last: ?Month = null,
    sums: ?Sums = null,
    pub const protobuf = .{
        .total = .{ 1, .sint }, .remaining = .{ 2, .sint }, .cards = 3, .months = 4, .purchases = 5, .count = 6, .last = 7, .sums = 8,
    };
};

/// An account to pick, under its groups by `depth`.
pub const Choice = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    depth: u32 = 0,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .depth = 3 };
};

pub const Choices = struct {
    accounts: []const Choice = &.{},
    pub const protobuf = .{ .accounts = 1 };
};

/// Lançar: a saída leaves `account` for `category`; an entrada (`income`) comes from `category` into `account`.
pub const Launch = struct {
    income: bool = false,
    description: []const u8 = "",
    note: []const u8 = "",
    cents: i64 = 0,
    day: i32 = 0,
    /// 0 or 1 for none.
    installments: u32 = 0,
    realized: bool = false,
    account: ?Id = null,
    category: ?Id = null,
    pub const protobuf = .{
        .income = 1, .description = .{ 2, .string }, .note = .{ 3, .string }, .cents = .{ 4, .sint }, .day = .{ 5, .sint },
        .installments = 6, .realized = 7, .account = 8, .category = 9,
    };
};

/// The transaction written.
pub const Launched = struct {
    transaction: Id = @splat(0),
    pub const protobuf = .{ .transaction = 1 };
};

// To the wire.

pub fn showOf(show: Show) statements.Show {
    return switch (show) {
        .both => .both,
        .realized => .realized,
        .planned => .planned,
    };
}

pub fn statementOf(scratch: Allocator, found: entries.Statement) Allocator.Error!Statement {
    const accounts = try scratch.alloc(StatementAccount, found.accounts.len);
    for (accounts, found.accounts) |*slot, account| {
        slot.* = .{ .id = account.id, .name = account.name, .group = groupOf(account.group), .checked = account.checked };
    }
    const lines = try scratch.alloc(Line, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{
        .transaction = line.transaction,
        .day = date.serial(line.day),
        .accounts = line.accounts,
        .path = line.path,
        .name = line.name,
        .value = line.value.cents,
        .planned = line.planned,
        .number = line.number,
        .count = line.count,
        .gross = line.gross.cents,
    };
    const figures: ?Figures = if (found.figures) |sums| .{
        .opening = sums.opening.cents,
        .increases = sums.increases.cents,
        .decreases = sums.decreases.cents,
        .closing = sums.closing().cents,
    } else null;
    return .{ .accounts = accounts, .figures = figures, .lines = lines };
}

fn groupOf(group: entries.Group) Group {
    return switch (group) {
        .bank => .bank,
        .credit => .credit,
        .broker => .broker,
    };
}

pub fn installmentsOf(scratch: Allocator, found: entries.Installments) Allocator.Error!Installments {
    const cards = try scratch.alloc(CardTotal, found.cards.len);
    for (cards, found.cards) |*slot, card| {
        slot.* = .{ .card = card.card, .total = card.total.cents, .count = card.count, .ending = card.ending, .due = date.serial(card.due) };
    }
    const months = try scratch.alloc(MonthTotal, found.months.len);
    for (months, found.months) |*slot, month| slot.* = .{ .year = month.month.year, .month = month.month.month, .total = month.total.cents };
    const purchases = try scratch.alloc(Purchase, found.purchases.len);
    for (purchases, found.purchases) |*slot, purchase| slot.* = .{
        .transaction = purchase.transaction,
        .name = purchase.name,
        .card = purchase.card,
        .number = purchase.number,
        .count = purchase.count,
        .value = purchase.value.cents,
        .remaining = purchase.remaining.cents,
        .progress = purchase.progress,
        .total = purchase.total.cents,
        .first = .of(purchase.first),
        .last = .of(purchase.last),
        .due = date.serial(purchase.due),
    };
    return .{
        .total = found.total.cents,
        .remaining = found.remaining.cents,
        .cards = cards,
        .months = months,
        .purchases = purchases,
        .count = found.count,
        .last = if (found.last) |last| .of(last) else null,
        .sums = .{ .value = found.sums.value.cents, .total = found.sums.total.cents, .remaining = found.sums.remaining.cents },
    };
}

pub fn choicesOf(scratch: Allocator, found: []const entries.Choice) Allocator.Error!Choices {
    const accounts = try scratch.alloc(Choice, found.len);
    for (accounts, found) |*slot, choice| slot.* = .{ .id = choice.id, .name = choice.name, .depth = choice.depth };
    return .{ .accounts = accounts };
}

// From the wire.

/// What Lançar asks, as the use case takes it; `error.Invalid` for a day that is no day or installments out of range.
pub fn launchFrom(launch: Launch, id: Id) error{Invalid}!entries.Launch {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    return .{
        .id = id,
        .income = launch.income,
        .description = launch.description,
        .note = launch.note,
        .cents = launch.cents,
        .day = try ledger_wire.day(launch.day),
        .installments = std.math.cast(u16, @max(launch.installments, 1)) orelse return error.Invalid,
        .realized = launch.realized,
        .account = launch.account,
        .category = launch.category,
    };
}
