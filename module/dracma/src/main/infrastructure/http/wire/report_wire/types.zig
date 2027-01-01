//! The types of `wire/report_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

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

// From the wire: the reports the client draws. What is not of the sizes a report has is `error.Invalid`.

/// What stops a report on the way in: one not of the sizes it has, or no memory.
pub const Error = Allocator.Error || error{Invalid};
