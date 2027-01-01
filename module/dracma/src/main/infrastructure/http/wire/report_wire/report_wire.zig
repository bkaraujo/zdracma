//! The functions of `wire/report_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const overview = @import("application/reporting.zig").overview;
const worth = @import("application/reporting.zig").worth;
const Money = @import("domain/shared.zig").money.Money;
const types = @import("infrastructure/http/wire/report_wire/types.zig");
const Entry = types.Entry;
const Error = types.Error;
const Evolution = types.Evolution;
const EvolutionCell = types.EvolutionCell;
const EvolutionDetail = types.EvolutionDetail;
const EvolutionKind = types.EvolutionKind;
const EvolutionRow = types.EvolutionRow;
const Home = types.Home;
const HomeMonth = types.HomeMonth;
const Memory = types.Memory;
const MemoryLine = types.MemoryLine;
const NetWorth = types.NetWorth;
const WorthPart = types.WorthPart;
const WorthRow = types.WorthRow;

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

    const date = @import("commons/time.zig").date;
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
