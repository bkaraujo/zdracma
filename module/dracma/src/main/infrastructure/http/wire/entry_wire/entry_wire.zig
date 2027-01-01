//! The functions of `wire/entry_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const drawers = @import("application/entries.zig").drawer;
const date = @import("commons/time.zig").date;
const ids = @import("domain/shared.zig").id;
const types = @import("infrastructure/http/wire/entry_wire/types.zig");
const Entry = types.Entry;
const EntryChoice = types.EntryChoice;
const EntryEdit = types.EntryEdit;
const EntryLine = types.EntryLine;
const EntryYear = types.EntryYear;
const Id = types.Id;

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
    return date.ofSerial(value) orelse error.Invalid;
}
