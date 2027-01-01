//! The functions of `entries/drawer`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/entries/drawer/types.zig");
const Drawer = types.Drawer;
const Edit = types.Edit;
const EditedLine = types.EditedLine;
const Outcome = types.Outcome;
const Row = types.Row;
const Saved = types.Saved;
const Seen = types.Seen;
const Sheet = types.Sheet;
const Year = types.Year;
const entries = @import("application/entries/use_case.zig");
const Ledger = @import("domain/ledger.zig").Ledger;
const lines = @import("domain/ledger.zig").transaction.lines;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const reversals = @import("domain/ledger.zig").transaction.reversal;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What the drawer of the entry `id` reads of the ledger: the entry, and the projects it picks an item from.
pub fn part(id: Id) @import("application/ledger.zig").Part {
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

    const Money = @import("domain/shared.zig").money.Money;
    line.amount = Money.of(each.cents);
    line.due = each.day;
    line.installment = if (each.installment == 0) null else each.installment;
    line.item = each.item;
    const memo = std.mem.trim(u8, each.memo, " ");
    line.memo = if (memo.len == 0) null else memo;
    return .{ .done = line };
}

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
