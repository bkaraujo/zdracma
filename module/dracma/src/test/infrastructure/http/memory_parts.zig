//! A ledger in memory cut down to the part a screen shows, as `finance_reading.part` reads it from the database: the legs
//! added up by account and month (`finance.account_month_sum`), and no transaction but those listed.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ports/shared_ledger.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const MonthTotal = ledgers.MonthTotal;
const model = @import("domain/ledger/transaction.zig");
const replicas = @import("domain/replication/replica.zig");
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;

pub fn cut(replica: *replicas.Replica, part: shared.Part) !void {
    const arena = replica.arena.allocator();
    const ledger = &replica.ledger;
    const totals = if (part.totals) |months| try within(arena, try totalsOf(ledger, arena), months) else null;
    var out: std.ArrayList(Id) = .empty;
    for (ledger.transactions.all()) |transaction| {
        const kept = for (transaction.legs) |leg| {
            if (lists(ledger, part.listed, transaction, leg)) break true;
        } else false;
        if (!kept) try out.append(arena, transaction.id);
    }
    for (out.items) |each| ledger.transactions.remove(each);
    ledger.totals = totals;
}

/// Whether the leg puts its transaction in the list.
fn lists(ledger: *const Ledger, listed: shared.Listed, transaction: model.Transaction, leg: model.Leg) bool {
    const day = transaction.effective(leg);
    return switch (listed) {
        .none => false,
        .account => |of| of.days.contains(day) and ledger.chart.within(leg.account, of.id),
        .installments => |days| days.contains(day) and transaction.installed() and
            leg.kind == .purchase and leg.installment != null and leg.direction == .incoming,
        .days => |days| days.contains(day),
        .one => |id| std.mem.eql(u8, &transaction.id, &id),
        .items => |project| if (ledger.projects.items.get(leg.item orelse return false)) |item|
            project == null or std.mem.eql(u8, &item.project, &project.?)
        else
            false,
        .money => |days| days.contains(day) and @import("domain/reporting/cash_flow.zig").isMoney(ledger, leg.account),
    };
}

/// Every account, by month, with what it held at the end of each.
pub fn totalsOf(ledger: *const Ledger, arena: Allocator) ![]MonthTotal {
    const Key = struct { account: Id, month: date.YearMonth };
    var found: std.array_hash_map.Auto(Key, MonthTotal) = .empty;

    const periods = @import("domain/ledger/period.zig");
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            const key: Key = .{ .account = leg.account, .month = date.monthOf(transaction.effective(leg)) };
            const total = (try found.getOrPutValue(arena, key, .{ .account = key.account, .month = key.month })).value_ptr;
            const realized = periods.isRealized(transaction, leg);
            const slot = switch (leg.direction) {
                .incoming => if (realized) &total.incoming else &total.planned_incoming,
                .outgoing => if (realized) &total.outgoing else &total.planned_outgoing,
            };
            slot.* = slot.plus(leg.amount);
            const installment = transaction.installed() and leg.kind == .purchase and leg.installment != null;
            if (installment and leg.direction == .incoming and !transaction.reversed(leg.number())) {
                total.installments = total.installments.plus(leg.amount);
            }
        }
    }
    std.mem.sort(MonthTotal, found.values(), {}, struct {
        fn before(_: void, a: MonthTotal, b: MonthTotal) bool {
            const accounts = std.mem.order(u8, &a.account, &b.account);
            return if (accounts == .eq) date.until(a.month, b.month) > 0 else accounts == .lt;
        }
    }.before);
    var last: ?MonthTotal = null;
    for (found.values()) |*total| {
        const before = if (last) |each| if (std.mem.eql(u8, &each.account, &total.account)) each else null else null;
        const net = total.incoming.minus(total.outgoing);
        total.balance = net;
        total.balance_planned = net.plus(total.planned_incoming).minus(total.planned_outgoing);
        if (before) |each| {
            total.balance = total.balance.plus(each.balance);
            total.balance_planned = total.balance_planned.plus(each.balance_planned);
        }
        last = total.*;
    }
    return found.values();
}

/// Those of the months, and of each account the last one before them.
fn within(arena: Allocator, totals: []const MonthTotal, months: shared.Months) ![]const MonthTotal {
    var out: std.ArrayList(MonthTotal) = .empty;
    for (totals, 0..) |total, at| {
        if (date.until(total.month, months.last) < 0) continue;
        const before = date.until(total.month, months.first) > 0;
        const next = if (at + 1 < totals.len) totals[at + 1] else null;
        const followed = if (next) |each| std.mem.eql(u8, &each.account, &total.account) and date.until(each.month, months.first) > 0 else false;
        if (!before or !followed) try out.append(arena, total);
    }
    return out.items;
}
