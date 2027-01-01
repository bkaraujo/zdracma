//! The types of `wire/entry_wire`.

/// An id on the wire: its 16 bytes.
pub const Id = [16]u8;

/// A line, or a reversal or refund (`refund`).
pub const EntryLine = struct {
    /// 0 for what is paid at once.
    installment: u32 = 0,
    day: i32 = 0,
    from: Id = @splat(0),
    to: Id = @splat(0),
    cents: i64 = 0,
    memo: []const u8 = "",
    item: ?Id = null,
    from_name: []const u8 = "",
    to_name: []const u8 = "",
    item_name: []const u8 = "",
    locked: bool = false,
    reversible: bool = false,
    refund: bool = false,
    pub const protobuf = .{
        .installment = 1, .day = .{ 2, .sint }, .from = 3, .to = 4, .cents = .{ 5, .sint }, .memo = .{ 6, .string },
        .item = 7, .from_name = .{ 8, .string }, .to_name = .{ 9, .string }, .item_name = .{ 10, .string },
        .locked = 11, .reversible = 12, .refund = 13,
    };
};

/// A year the lines of the purchase fall in: how many, and what they move.
pub const EntryYear = struct {
    year: u32 = 0,
    count: u32 = 0,
    cents: i64 = 0,
    pub const protobuf = .{ .year = 1, .count = 2, .cents = .{ 3, .sint } };
};

/// An account or an item to pick, under its groups by `depth`; one not `pickable` only shows where the others are.
pub const EntryChoice = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    depth: u32 = 0,
    pickable: bool = false,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .depth = 3, .pickable = 4 };
};

/// The drawer as it shows a transaction: its lines, its reversals and refunds (`undoings`), the years they fall in,
/// and the accounts and items to pick from.
pub const Entry = struct {
    version: u64 = 0,
    title: []const u8 = "",
    note: []const u8 = "",
    day: i32 = 0,
    value: i64 = 0,
    realized: bool = false,
    installments: u32 = 0,
    lines: []const EntryLine = &.{},
    undoings: []const EntryLine = &.{},
    years: []const EntryYear = &.{},
    accounts: []const EntryChoice = &.{},
    items: []const EntryChoice = &.{},
    pub const protobuf = .{
        .version = 1, .title = .{ 2, .string }, .note = .{ 3, .string }, .day = .{ 4, .sint }, .value = .{ 5, .sint },
        .realized = 6, .installments = 7, .lines = 8, .undoings = 9, .years = 10, .accounts = 11, .items = 12,
    };
};

/// A line as it was edited: `source` is its place among the lines read (none for a new one).
pub const EditLine = struct {
    source: ?u32 = null,
    from: ?Id = null,
    to: ?Id = null,
    day: i32 = 0,
    installment: u32 = 0,
    memo: []const u8 = "",
    item: ?Id = null,
    cents: i64 = 0,
    pub const protobuf = .{
        .source = 1, .from = 2, .to = 3, .day = .{ 4, .sint }, .installment = 5, .memo = .{ 6, .string }, .item = 7,
        .cents = .{ 8, .sint },
    };
};

/// Salvar: the transaction as it was left in the drawer, with all of its lines, over the `version` the drawer read.
pub const EntryEdit = struct {
    version: u64 = 0,
    title: []const u8 = "",
    note: []const u8 = "",
    realized: bool = false,
    lines: []const EditLine = &.{},
    pub const protobuf = .{ .version = 1, .title = .{ 2, .string }, .note = .{ 3, .string }, .realized = 4, .lines = 5 };
};

/// Estornar the installment `number` on `day`; or, with `undo`, take back the reversal or refund at place `number`.
pub const EntryReversal = struct {
    version: u64 = 0,
    undo: bool = false,
    number: u32 = 0,
    day: i32 = 0,
    pub const protobuf = .{ .version = 1, .undo = 2, .number = 3, .day = .{ 4, .sint } };
};
