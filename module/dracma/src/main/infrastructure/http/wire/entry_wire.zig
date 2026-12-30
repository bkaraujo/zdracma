//! The messages of the drawer of an entry, in Protocol Buffers (`commons/protobuf.zig`): what it shows comes ready from
//! the server, and Salvar, Estornar and taking a reversal back go as these. Ids travel as their 16 bytes, money as cents,
//! a day as days since 1970-01-01. `version` is that of the ledger the drawer read: a change over another is a conflict.
const std = @import("std");
const Allocator = std.mem.Allocator;

const drawers = @import("application/usecases/drawer_use_case.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");

/// An id on the wire: its 16 bytes.
const Id = [16]u8;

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

pub fn entryOf(scratch: Allocator, found: drawers.Drawer, version: u64) Allocator.Error!Entry {
    const years = try scratch.alloc(EntryYear, found.years.len);
    for (years, found.years) |*slot, year| slot.* = .{ .year = year.year, .count = @intCast(year.count), .cents = year.cents };
    const tx = found.found;
    return .{
        .version = version,
        .title = tx.shown(),
        .note = tx.note orelse "",
        .day = date.serial(tx.date),
        .value = tx.amount().cents,
        .realized = tx.realized,
        .installments = tx.installments,
        .lines = try linesOf(scratch, found.rows),
        .undoings = try linesOf(scratch, found.undoings),
        .years = years,
        .accounts = try choicesOf(scratch, found.accounts),
        .items = try choicesOf(scratch, found.items),
    };
}

fn linesOf(scratch: Allocator, rows: []const drawers.Row) Allocator.Error![]const EntryLine {
    const result = try scratch.alloc(EntryLine, rows.len);
    for (result, rows) |*slot, row| slot.* = .{
        .installment = row.line.installment orelse 0,
        .day = date.serial(row.day),
        .from = row.line.from,
        .to = row.line.to,
        .cents = row.line.amount.cents,
        .memo = row.line.memo orelse "",
        .item = row.line.item,
        .from_name = row.from,
        .to_name = row.to,
        .item_name = row.item,
        .locked = row.locked,
        .reversible = row.reversible,
        .refund = row.line.kind == .refund,
    };
    return result;
}

fn choicesOf(scratch: Allocator, list: anytype) Allocator.Error![]const EntryChoice {
    const result = try scratch.alloc(EntryChoice, list.len);
    for (result, list) |*slot, choice| {
        slot.* = .{ .id = choice.id, .name = choice.name, .depth = choice.depth, .pickable = choice.pickable };
    }
    return result;
}

/// What came of the drawer, for the use case; a day or an installment out of range is invalid.
pub fn editFrom(scratch: Allocator, body: EntryEdit, id: Id, source: ids.Source) (Allocator.Error || error{Invalid})!drawers.Edit {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const sent = try scratch.alloc(drawers.EditedLine, body.lines.len);
    for (sent, body.lines) |*slot, line| slot.* = .{
        .source = line.source,
        .from = line.from,
        .to = line.to,
        .day = try ledger_wire.day(line.day),
        .installment = std.math.cast(u16, line.installment) orelse return error.Invalid,
        .memo = line.memo,
        .item = line.item,
        .cents = line.cents,
    };
    return .{ .id = id, .title = body.title, .note = body.note, .realized = body.realized, .lines = sent, .source = source };
}

/// The drawer as the client draws it (the lists it picks from stay out); `error.Invalid` for what is not of its sizes.
pub fn sheetFrom(scratch: Allocator, sent: Entry) (Allocator.Error || error{Invalid})!drawers.Sheet {
    const years = try scratch.alloc(drawers.Year, sent.years.len);
    for (years, sent.years) |*slot, year| slot.* = .{
        .year = std.math.cast(u16, year.year) orelse return error.Invalid,
        .count = year.count,
        .cents = year.cents,
    };
    return .{
        .title = sent.title,
        .note = if (sent.note.len == 0) null else sent.note,
        .day = try dayFrom(sent.day),
        .value = .of(sent.value),
        .realized = sent.realized,
        .installments = std.math.cast(u16, sent.installments) orelse return error.Invalid,
        .lines = try seenFrom(scratch, sent.lines),
        .undoings = try seenFrom(scratch, sent.undoings),
        .years = years,
    };
}

fn seenFrom(scratch: Allocator, sent: []const EntryLine) (Allocator.Error || error{Invalid})![]const drawers.Seen {
    const result = try scratch.alloc(drawers.Seen, sent.len);
    for (result, sent) |*slot, line| slot.* = .{
        .installment = std.math.cast(u16, line.installment) orelse return error.Invalid,
        .day = try dayFrom(line.day),
        .from = line.from_name,
        .to = line.to_name,
        .memo = if (line.memo.len == 0) null else line.memo,
        .item = line.item_name,
        .value = .of(line.cents),
        .locked = line.locked,
        .reversible = line.reversible,
        .refund = line.refund,
    };
    return result;
}

fn dayFrom(value: i32) error{Invalid}!date.Date {
    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    return ledger_wire.day(value) catch error.Invalid;
}
