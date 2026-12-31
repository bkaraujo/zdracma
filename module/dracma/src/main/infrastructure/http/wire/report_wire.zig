//! The messages of the reports the server computes (Início, Evolução and Patrimônio), in Protocol Buffers
//! (`commons/protobuf.zig`): what a report shows comes ready from the server, and the client only draws it. Ids travel
//! as their 16 bytes, money as cents, a day as days since 1970-01-01, a share in hundredths of a percent. Every default
//! is the zero of its type, as the wire leaves it out.
const std = @import("std");
const Allocator = std.mem.Allocator;

const overview = @import("application/usecases/overview_use_case.zig");
const worth = @import("application/usecases/worth_use_case.zig");
const Money = @import("domain/shared.zig").money.Money;

/// An id on the wire: its 16 bytes.
const Id = [16]u8;

/// What came into and went out of the accounts of money in a month.
pub const HomeMonth = struct {
    year: u32 = 0,
    month: u32 = 0,
    incoming: i64 = 0,
    outgoing: i64 = 0,
    pub const protobuf = .{ .year = 1, .month = 2, .incoming = .{ 3, .sint }, .outgoing = .{ 4, .sint } };
};

/// Início: the months, the oldest first, and their sums; `net` is what came in less what went out.
pub const Home = struct {
    months: []const HomeMonth = &.{},
    incoming: i64 = 0,
    outgoing: i64 = 0,
    net: i64 = 0,
    pub const protobuf = .{ .months = 1, .incoming = .{ 2, .sint }, .outgoing = .{ 3, .sint }, .net = .{ 4, .sint } };
};

/// What a row of Evolução is; converted to and from the use case's by number, as `Heat` and `WorthKind`.
pub const EvolutionKind = enum(u32) { income = 0, expense = 1, result = 2 };

/// An expense month well above its average, or well below it.
pub const Heat = enum(u32) { none = 0, high = 1, low = 2 };

/// A value of Evolução; `share` of the month's income, for an expense month with income.
pub const EvolutionCell = struct {
    value: i64 = 0,
    share: ?i64 = null,
    heat: Heat = .none,
    pub const protobuf = .{ .value = .{ 1, .sint }, .share = .{ 2, .sint }, .heat = 3 };
};

/// Receitas, an account right under Despesas (`color` 1 and up for a group of them) or the result (no id): the twelve
/// months, then the total and the average.
pub const EvolutionRow = struct {
    id: ?Id = null,
    name: []const u8 = "",
    kind: EvolutionKind = .income,
    color: u32 = 0,
    cells: []const EvolutionCell = &.{},
    depth: u32 = 0,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .kind = 3, .color = 4, .cells = 5, .depth = 6 };
};

/// Evolução of a year.
pub const Evolution = struct {
    year: u32 = 0,
    rows: []const EvolutionRow = &.{},
    pub const protobuf = .{ .year = 1, .rows = 2 };
};

/// A transaction of a value of a report: the day it counts, what it says and how much of it is in the value.
pub const Entry = struct {
    day: i32 = 0,
    description: []const u8 = "",
    value: i64 = 0,
    transaction: Id = @splat(0),
    pub const protobuf = .{ .day = .{ 1, .sint }, .description = .{ 2, .string }, .value = .{ 3, .sint }, .transaction = 4 };
};

/// What a value of Evolução is: the path of its account, the value and its transactions, the latest first.
pub const EvolutionDetail = struct {
    title: []const u8 = "",
    value: i64 = 0,
    entries: []const Entry = &.{},
    pub const protobuf = .{ .title = .{ 1, .string }, .value = .{ 2, .sint }, .entries = 3 };
};

/// What a row of Patrimônio is: a root (Ativo or Passivo), an account under one, or the net worth.
pub const WorthKind = enum(u32) { group = 0, account = 1, total = 2 };

/// A row of Patrimônio: the balance at the end of each month, as it adds to the net worth, and the change in the year.
pub const WorthRow = struct {
    id: ?Id = null,
    name: []const u8 = "",
    depth: u32 = 0,
    kind: WorthKind = .group,
    color: u32 = 0,
    balances: []const i64 = &.{},
    variation: i64 = 0,
    liability: bool = false,
    pub const protobuf = .{
        .id = 1, .name = .{ 2, .string }, .depth = 3, .kind = 4, .color = 5, .balances = .{ 6, .sint }, .variation = .{ 7, .sint },
        .liability = 8,
    };
};

/// A part of the assets in the month of the figures.
pub const WorthPart = struct {
    name: []const u8 = "",
    color: u32 = 0,
    balance: i64 = 0,
    share: i64 = 0,
    pub const protobuf = .{ .name = .{ 1, .string }, .color = 2, .balance = .{ 3, .sint }, .share = .{ 4, .sint } };
};

/// Patrimônio of a year: `last` is the month of the figures (0 to 11); `growth` is none with nothing before the year.
pub const NetWorth = struct {
    year: u32 = 0,
    last: u32 = 0,
    rows: []const WorthRow = &.{},
    worth: []const i64 = &.{},
    assets: i64 = 0,
    assets_change: i64 = 0,
    liabilities: i64 = 0,
    month_change: i64 = 0,
    previous: i64 = 0,
    grown: i64 = 0,
    growth: ?i64 = null,
    parts: []const WorthPart = &.{},
    pub const protobuf = .{
        .year = 1, .last = 2, .rows = 3, .worth = .{ 4, .sint }, .assets = .{ 5, .sint }, .assets_change = .{ 6, .sint },
        .liabilities = .{ 7, .sint }, .month_change = .{ 8, .sint }, .previous = .{ 9, .sint }, .grown = .{ 10, .sint },
        .growth = .{ 11, .sint }, .parts = 12,
    };
};

/// A step of the memória de cálculo; `strong` for the result it comes to.
pub const MemoryLine = struct {
    label: []const u8 = "",
    value: i64 = 0,
    strong: bool = false,
    pub const protobuf = .{ .label = .{ 1, .string }, .value = .{ 2, .sint }, .strong = 3 };
};

/// The memória de cálculo of a value of Patrimônio.
pub const Memory = struct {
    title: []const u8 = "",
    lines: []const MemoryLine = &.{},
    entries: []const Entry = &.{},
    pub const protobuf = .{ .title = .{ 1, .string }, .lines = 2, .entries = 3 };
};

// To the wire.

pub fn homeOf(scratch: Allocator, found: overview.Home) Allocator.Error!Home {
    const months = try scratch.alloc(HomeMonth, found.months.len);
    for (months, found.months) |*slot, month| slot.* = .{
        .year = month.month.year,
        .month = month.month.month,
        .incoming = month.incoming.cents,
        .outgoing = month.outgoing.cents,
    };
    return .{ .months = months, .incoming = found.incoming.cents, .outgoing = found.outgoing.cents, .net = found.net.cents };
}

pub fn evolutionOf(scratch: Allocator, found: overview.Evolution) Allocator.Error!Evolution {
    const rows = try scratch.alloc(EvolutionRow, found.rows.len);
    for (rows, found.rows) |*slot, row| {
        const cells = try scratch.alloc(EvolutionCell, row.cells.len);
        for (cells, row.cells) |*cell, each| {
            cell.* = .{ .value = each.value.cents, .share = each.share, .heat = @enumFromInt(@intFromEnum(each.heat)) };
        }
        const kind: EvolutionKind = @enumFromInt(@intFromEnum(row.kind));
        slot.* = .{ .id = row.id, .name = row.name, .kind = kind, .color = row.color, .cells = cells, .depth = row.depth };
    }
    return .{ .year = found.year, .rows = rows };
}

pub fn detailOf(scratch: Allocator, found: overview.Detail) Allocator.Error!EvolutionDetail {
    return .{ .title = found.title, .value = found.value.cents, .entries = try entriesOf(scratch, found.entries) };
}

pub fn netWorthOf(scratch: Allocator, found: worth.NetWorth) Allocator.Error!NetWorth {
    const rows = try scratch.alloc(WorthRow, found.rows.len);
    for (rows, found.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = row.depth,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .balances = try centsOf(scratch, &row.balances),
        .variation = row.variation.cents,
        .liability = row.liability,
    };
    const parts = try scratch.alloc(WorthPart, found.parts.len);
    for (parts, found.parts) |*slot, part| slot.* = .{ .name = part.name, .color = part.color, .balance = part.balance.cents, .share = part.share };
    return .{
        .year = found.year,
        .last = found.last,
        .rows = rows,
        .worth = try centsOf(scratch, &found.worth),
        .assets = found.assets.cents,
        .assets_change = found.assets_change.cents,
        .liabilities = found.liabilities.cents,
        .month_change = found.month_change.cents,
        .previous = found.previous.cents,
        .grown = found.grown.cents,
        .growth = found.growth,
        .parts = parts,
    };
}

pub fn memoryOf(scratch: Allocator, found: worth.Memory) Allocator.Error!Memory {
    const lines = try scratch.alloc(MemoryLine, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{ .label = line.label, .value = line.value.cents, .strong = line.strong };
    return .{ .title = found.title, .lines = lines, .entries = try entriesOf(scratch, found.entries) };
}

fn entriesOf(scratch: Allocator, found: []const overview.Entry) Allocator.Error![]const Entry {
    const result = try scratch.alloc(Entry, found.len);

    const date = @import("domain/shared.zig").date;
    for (result, found) |*slot, entry| slot.* = .{
        .transaction = entry.transaction,
        .day = date.serial(entry.day),
        .description = entry.description,
        .value = entry.value.cents,
    };
    return result;
}

fn centsOf(scratch: Allocator, values: []const Money) Allocator.Error![]const i64 {
    const result = try scratch.alloc(i64, values.len);
    for (result, values) |*slot, value| slot.* = value.cents;
    return result;
}

// From the wire: the reports the client draws. What is not of the sizes a report has is `error.Invalid`.

/// What stops a report on the way in: one not of the sizes it has, or no memory.
pub const Error = Allocator.Error || error{Invalid};

pub fn homeFrom(scratch: Allocator, sent: Home) Error!overview.Home {
    const months = try scratch.alloc(overview.Moved, sent.months.len);
    for (months, sent.months) |*slot, month| {
        if (month.month < 1 or month.month > 12) return error.Invalid;
        slot.* = .{
            .month = .{ .year = std.math.cast(u16, month.year) orelse return error.Invalid, .month = @intCast(month.month) },
            .incoming = .of(month.incoming),
            .outgoing = .of(month.outgoing),
        };
    }
    return .{ .months = months, .incoming = .of(sent.incoming), .outgoing = .of(sent.outgoing), .net = .of(sent.net) };
}

pub fn evolutionFrom(scratch: Allocator, sent: Evolution) Error!overview.Evolution {
    const rows = try scratch.alloc(overview.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| {
        var cells: [14]overview.Cell = undefined;
        if (row.cells.len != cells.len) return error.Invalid;
        for (&cells, row.cells) |*cell, each| {
            cell.* = .{ .value = .of(each.value), .share = each.share, .heat = @enumFromInt(@intFromEnum(each.heat)) };
        }
        slot.* = .{
            .id = row.id,
            .name = row.name,
            .kind = @enumFromInt(@intFromEnum(row.kind)),
            .color = row.color,
            .cells = cells,
            .depth = std.math.cast(u8, row.depth) orelse return error.Invalid,
        };
    }
    return .{ .year = std.math.cast(u16, sent.year) orelse return error.Invalid, .rows = rows };
}

pub fn detailFrom(scratch: Allocator, sent: EvolutionDetail) Error!overview.Detail {
    return .{ .title = sent.title, .value = .of(sent.value), .entries = try entriesFrom(scratch, sent.entries) };
}

pub fn netWorthFrom(scratch: Allocator, sent: NetWorth) Error!worth.NetWorth {
    if (sent.last >= 12) return error.Invalid;
    const rows = try scratch.alloc(worth.Row, sent.rows.len);
    for (rows, sent.rows) |*slot, row| slot.* = .{
        .id = row.id,
        .name = row.name,
        .depth = std.math.cast(u8, row.depth) orelse return error.Invalid,
        .kind = @enumFromInt(@intFromEnum(row.kind)),
        .color = row.color,
        .balances = try monthsFrom(row.balances),
        .variation = .of(row.variation),
        .liability = row.liability,
    };
    const parts = try scratch.alloc(worth.Part, sent.parts.len);
    for (parts, sent.parts) |*slot, part| {
        slot.* = .{ .name = part.name, .color = part.color, .balance = .of(part.balance), .share = part.share };
    }
    return .{
        .year = std.math.cast(u16, sent.year) orelse return error.Invalid,
        .last = @intCast(sent.last),
        .rows = rows,
        .worth = try monthsFrom(sent.worth),
        .assets = .of(sent.assets),
        .assets_change = .of(sent.assets_change),
        .liabilities = .of(sent.liabilities),
        .month_change = .of(sent.month_change),
        .previous = .of(sent.previous),
        .grown = .of(sent.grown),
        .growth = sent.growth,
        .parts = parts,
    };
}

pub fn memoryFrom(scratch: Allocator, sent: Memory) Error!worth.Memory {
    const lines = try scratch.alloc(worth.Line, sent.lines.len);
    for (lines, sent.lines) |*slot, line| slot.* = .{ .label = line.label, .value = .of(line.value), .strong = line.strong };
    return .{ .title = sent.title, .lines = lines, .entries = try entriesFrom(scratch, sent.entries) };
}

fn entriesFrom(scratch: Allocator, sent: []const Entry) Error![]const overview.Entry {
    const result = try scratch.alloc(overview.Entry, sent.len);

    const days = @import("infrastructure/http/wire/ledger_wire.zig");
    for (result, sent) |*slot, entry| slot.* = .{
        .transaction = entry.transaction,
        .day = try days.day(entry.day),
        .description = entry.description,
        .value = .of(entry.value),
    };
    return result;
}

fn monthsFrom(sent: []const i64) error{Invalid}![12]Money {
    var result: [12]Money = undefined;
    if (sent.len != result.len) return error.Invalid;
    for (&result, sent) |*slot, cents| slot.* = .of(cents);
    return result;
}
