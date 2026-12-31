// imports: 11
//! Use case of the drawer of an entry (Extrato and Parcelamentos): what it shows comes ready (lines, names, years,
//! choices), and what it sends back (Salvar, Estornar, taking a reversal back) is turned into what the ledger decides on.
//! The results live in `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const entries = @import("application/usecases/entries_use_case.zig");
const date = @import("commons/time.zig").date;
const Ledger = @import("domain/ledger.zig").Ledger;
const lines = @import("domain/ledger.zig").transaction.lines;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const reversals = @import("domain/ledger.zig").transaction.reversal;
const updates = @import("domain/ledger.zig").transaction.update;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A line with the day it counts, the names of what it moves, and what can be done to it.
pub const Row = struct {
    line: lines.Line,
    day: date.Date,
    from: []const u8,
    to: []const u8,
    item: []const u8,
    /// Of a closed month: it stays as it is.
    locked: bool,
    /// Its installment has no reversal yet.
    reversible: bool,
};

/// A year the lines of the purchase fall in: how many, and what they move.
pub const Year = struct { year: u16, count: usize = 0, cents: i64 = 0 };

/// What the drawer of the transaction `found` shows.
pub const Drawer = struct {
    found: *const Transaction,
    rows: []const Row,
    /// The reversals and refunds.
    undoings: []const Row,
    years: []const Year,
    /// The accounts in use and the items of the open projects, to pick from.
    accounts: []const entries.Choice,
    items: []const entries.Choice,
};

/// A line as it comes back: `source` is the line it was (none for a new one).
pub const EditedLine = struct {
    source: ?u32 = null,
    from: ?Id = null,
    to: ?Id = null,
    day: date.Date,
    /// 0 for what is paid at once.
    installment: u16 = 0,
    memo: []const u8 = "",
    item: ?Id = null,
    cents: i64 = 0,
};

/// What Salvar sends back: the whole entry as it is to be, with all its lines.
pub const Edit = struct {
    id: Id,
    title: []const u8,
    note: []const u8 = "",
    realized: bool = true,
    lines: []const EditedLine,
    source: ids.Source,
};

/// A line of the drawer as it shows: the names of what it moves, not their ids.
pub const Seen = struct {
    /// Zero for what is paid at once.
    installment: u16 = 0,
    day: date.Date,
    from: []const u8,
    to: []const u8,
    memo: ?[]const u8 = null,
    item: []const u8,
    value: Money,
    locked: bool = false,
    reversible: bool = false,
    refund: bool = false,
};

/// What the drawer of an entry shows, apart from the lists it picks from.
pub const Sheet = struct {
    title: []const u8,
    note: ?[]const u8 = null,
    day: date.Date,
    value: Money,
    realized: bool,
    installments: u16,
    lines: []const Seen,
    undoings: []const Seen,
    years: []const Year,
};

/// What the drawer of the entry `id` reads of the ledger: the entry, and the projects it picks an item from.
pub fn part(id: Id) @import("application/ports/shared_ledger.zig").Part {
    return .{ .projects = true, .listed = .{ .one = id } };
}

/// The entry `id` as the drawer shows it, or null when there is none.
pub fn sheet(scratch: Allocator, ledger: *const Ledger, id: Id) Allocator.Error!?Sheet {
    const found = try of(scratch, ledger, id) orelse return null;
    return .{
        .title = found.found.shown(),
        .note = found.found.note,
        .day = found.found.date,
        .value = found.found.amount(),
        .realized = found.found.realized,
        .installments = found.found.installments,
        .lines = try seen(scratch, found.rows),
        .undoings = try seen(scratch, found.undoings),
        .years = found.years,
    };
}

fn seen(scratch: Allocator, rows: []const Row) Allocator.Error![]const Seen {
    const result = try scratch.alloc(Seen, rows.len);
    for (result, rows) |*slot, row| slot.* = seenRow(row);
    return result;
}

/// The row as it shows.
pub fn seenRow(row: Row) Seen {
    return .{
        .installment = row.line.installment orelse 0,
        .day = row.day,
        .from = row.from,
        .to = row.to,
        .memo = row.line.memo,
        .item = row.item,
        .value = row.line.amount,
        .locked = row.locked,
        .reversible = row.reversible,
        .refund = row.line.kind == .refund,
    };
}

/// The entry `id`, or null when there is none.
pub fn of(scratch: Allocator, ledger: *const Ledger, id: Id) Allocator.Error!?Drawer {
    const found = ledger.transactions.find(id) orelse return null;
    const purchase = try lines.of(scratch, found.*, .purchase);
    return .{
        .found = found,
        .rows = try rowsOf(scratch, ledger, found, purchase),
        .undoings = try rowsOf(scratch, ledger, found, try lines.of(scratch, found.*, .undoing)),
        .years = try yearsOf(scratch, found, purchase),
        .accounts = try accountsOf(scratch, ledger),
        .items = try itemsOf(scratch, ledger),
    };
}

fn rowsOf(scratch: Allocator, ledger: *const Ledger, found: *const Transaction, list: []const lines.Line) Allocator.Error![]const Row {
    const names: entries.EntriesUseCase = .{ .ledger = ledger };
    const rows = try scratch.alloc(Row, list.len);
    for (rows, list) |*slot, line| {
        const day = lines.day(found.*, line);
        slot.* = .{
            .line = line,
            .day = day,
            .from = names.name(line.from),
            .to = names.name(line.to),
            .item = try itemName(scratch, ledger, line.item),
            .locked = ledger.isClosed(day),
            .reversible = !found.reversed(line.installment orelse 0),
        };
    }
    return rows;
}

/// The years of `purchase`, the lines of the entry, in order.
pub fn yearsOf(scratch: Allocator, found: *const Transaction, purchase: []const lines.Line) Allocator.Error![]const Year {
    var years: std.array_hash_map.Auto(u16, Year) = .empty;
    for (purchase) |line| {
        const year = lines.day(found.*, line).year;
        const entry = try years.getOrPutValue(scratch, year, .{ .year = year });
        entry.value_ptr.count += 1;
        entry.value_ptr.cents += line.amount.cents;
    }
    const result = years.values();
    std.mem.sort(Year, result, {}, struct {
        fn before(_: void, a: Year, b: Year) bool {
            return a.year < b.year;
        }
    }.before);
    return result;
}

fn accountsOf(scratch: Allocator, ledger: *const Ledger) Allocator.Error![]const entries.Choice {
    const use_case: entries.EntriesUseCase = .{ .ledger = ledger };
    var result: std.ArrayList(entries.Choice) = .empty;
    for (try use_case.choices(scratch)) |choice| {
        if (!ledger.chart.get(choice.id).inactive) try result.append(scratch, choice);
    }
    return result.items;
}

/// "Projeto · Item" of the open projects; an archived one takes no entry.
fn itemsOf(scratch: Allocator, ledger: *const Ledger) Allocator.Error![]const entries.Choice {
    const projects = &ledger.projects;
    var result: std.ArrayList(entries.Choice) = .empty;
    for (projects.items.values()) |item| {
        if (projects.isArchived(item.project)) continue;
        try result.append(scratch, .{ .id = item.id, .name = try itemName(scratch, ledger, item.id), .depth = 0 });
    }
    return result.items;
}

/// Salvar: the whole entry at once. A line of a closed month goes as it was, whatever came of it.
pub fn edited(scratch: Allocator, ledger: *const Ledger, edit: Edit) Allocator.Error!Outcome {
    const creation = @import("domain/ledger.zig").transaction.creation;
    const found = ledger.transactions.find(edit.id) orelse return .{ .refused = creation.missing(edit.id) };
    const stored = try lines.of(scratch, found.*, .purchase);
    const sent = try scratch.alloc(lines.Line, edit.lines.len);
    for (sent, edit.lines) |*slot, each| {
        const kept: ?lines.Line = if (each.source) |at| if (at < stored.len) stored[at] else null else null;
        slot.* = switch (saved(ledger, found, kept, each)) {
            .done => |line| line,
            .refused => |refusal| return .{ .refused = refusal },
        };
    }
    const note = std.mem.trim(u8, edit.note, " ");
    return .{ .done = .{
        .id = edit.id,
        .description = std.mem.trim(u8, edit.title, " "),
        .note = if (note.len == 0) null else note,
        .realized = edit.realized,
        .date = if (!found.installed() and edit.lines.len > 0) edit.lines[0].day else null,
        .legs = try lines.legsOf(scratch, sent, edit.source),
        .source = edit.source,
    } };
}

/// `each` over the line it was, or a new one; the line it was when that one is of a closed month.
fn saved(ledger: *const Ledger, found: *const Transaction, kept: ?lines.Line, each: EditedLine) Saved {
    const Refusal = @import("domain/shared.zig").refusal.Refusal;

    if (kept) |line| {
        if (ledger.isClosed(lines.day(found.*, line))) return .{ .done = line };
    }
    const from = each.from orelse return .{ .refused = Refusal.validation("entry.ui.legs.sides") };
    const to = each.to orelse return .{ .refused = Refusal.validation("entry.ui.legs.sides") };
    if (each.cents <= 0) return .{ .refused = Refusal.validation("entry.ui.legs.value") };
    var line = kept orelse lines.Line{ .from = from, .to = to, .amount = .zero };
    line.from = from;
    line.to = to;
    line.amount = Money.of(each.cents);
    line.due = each.day;
    line.installment = if (each.installment == 0) null else each.installment;
    line.item = each.item;
    const memo = std.mem.trim(u8, each.memo, " ");
    line.memo = if (memo.len == 0) null else memo;
    return .{ .done = line };
}

const Saved = @import("domain/shared.zig").refusal.Outcome(lines.Line);

pub const Outcome = @import("domain/shared.zig").refusal.Outcome(updates.UpdateSpec);

/// Reverses installment `number` (zero: what is paid at once) on `today`, keeping the reversals and refunds there are.
pub fn reversing(scratch: Allocator, found: *const Transaction, day: reversals.Day, source: ids.Source) Allocator.Error!reversals.ReverseSpec {
    const kept = try reversals.kept(scratch, found.*);
    const days = try std.mem.concat(scratch, reversals.Day, &.{ kept.days, &.{day} });
    return .{ .id = found.id, .days = days, .refunds = kept.refunds, .source = source };
}

/// Takes back the reversal or refund of `line`, keeping the others.
pub fn undoing(scratch: Allocator, found: *const Transaction, line: lines.Line, source: ids.Source) Allocator.Error!reversals.ReverseSpec {
    const kept = try reversals.kept(scratch, found.*);
    var days: std.ArrayList(reversals.Day) = .empty;
    for (kept.days) |day| {
        if (line.kind != .reversal or day.installment != (line.installment orelse 0)) try days.append(scratch, day);
    }
    var refunds: std.ArrayList(reversals.Refund) = .empty;
    var gone = line.kind != .refund;
    for (kept.refunds) |refund| {
        if (!gone and sameRefund(found.*, line, refund)) {
            gone = true;
        } else try refunds.append(scratch, refund);
    }
    return .{ .id = found.id, .days = days.items, .refunds = refunds.items, .source = source };
}

/// Whether `refund` is that of `line`: the same item (none in one written without its memo), value and day.
fn sameRefund(found: Transaction, line: lines.Line, refund: reversals.Refund) bool {
    const same = std.mem.eql(u8, refund.item, line.memo orelse "") and refund.amount.eql(line.amount);
    return same and std.meta.eql(refund.day, lines.day(found, line));
}

// coverage: off
/// "Projeto · Item", or a dash.
pub fn itemName(scratch: Allocator, ledger: *const Ledger, item: ?Id) Allocator.Error![]const u8 {
    const projects = &ledger.projects;
    const found = projects.items.get(item orelse return "—") orelse return "—";
    const project = projects.projects.get(found.project) orelse return found.description;
    return std.fmt.allocPrint(scratch, "{s} · {s}", .{ project.name, found.description });
}
