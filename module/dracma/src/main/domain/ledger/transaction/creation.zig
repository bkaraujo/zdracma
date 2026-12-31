//! Creating and removing transactions. These only decide: the answer is written with `Transactions.put` or `remove`.
//! `scratch` is an arena, and the answer borrows from it, from the spec and from the ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const closing = @import("domain/ledger/closing.zig");
const installments = @import("domain/ledger/installments.zig");
const check = @import("domain/ledger/transaction/check.zig");
const model = @import("domain/ledger/transaction/types.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

const Outcome = refusal.Outcome(Transaction);

/// A purchase in `total` installments, written from the number `first` on: the ones before it are left out.
pub const Plan = struct { total: u16, first: u16 = 1 };

/// A transaction as it is asked for; with a `plan`, its two legs are shared among the installments.
pub const CreateSpec = struct {
    id: ids.Id,
    /// The original text, as of a bank; never changes.
    name: ?[]const u8 = null,
    description: []const u8,
    date: date.Date,
    note: ?[]const u8 = null,
    realized: bool = true,
    plan: ?Plan = null,
    legs: []const Leg,
    /// Ids of the legs a plan makes.
    source: ids.Source,
};

pub fn create(ledger: *const Ledger, scratch: Allocator, spec: CreateSpec) Allocator.Error!Outcome {
    var draft = try drafted(scratch, spec);
    if (textRefusal(draft)) |refused| return .{ .refused = refused };
    const found = if (spec.plan) |plan| try planned(ledger, scratch, spec, &draft, plan) else try typed(ledger, scratch, &draft);
    if (found) |refused| return .{ .refused = refused };
    if (closing.daysRefusal(draft)) |refused| return .{ .refused = refused };
    if (closing.allowCreate(ledger, draft)) |refused| return .{ .refused = refused };

    const marks = @import("domain/ledger/transaction/marks.zig");
    return .{ .done = try marks.resolve(scratch, null, draft) };
}

fn drafted(scratch: Allocator, spec: CreateSpec) Allocator.Error!Transaction {
    return .{
        .id = spec.id,
        .name = if (spec.name) |name| try check.clean(scratch, name) else null,
        .description = try check.clean(scratch, spec.description),
        .note = try check.optional(scratch, spec.note),
        .date = spec.date,
        .realized = spec.realized,
        .legs = try check.built(scratch, spec.legs),
    };
}

fn planned(ledger: *const Ledger, scratch: Allocator, spec: CreateSpec, draft: *Transaction, plan: Plan) Allocator.Error!?Refusal {
    if (planRefusal(ledger, plan, draft.legs)) |refused| return refused;
    draft.installments = plan.total;
    draft.legs = try bought(scratch, spec, plan, draft.legs);
    return null;
}

fn typed(ledger: *const Ledger, scratch: Allocator, draft: *Transaction) Allocator.Error!?Refusal {
    if (check.legsOf(&ledger.chart, draft.legs)) |refused| return refused;
    return numbered(ledger, scratch, draft);
}

pub fn delete(ledger: *const Ledger, id: ids.Id) refusal.Outcome(ids.Id) {
    const stored = ledger.transactions.find(id) orelse return .{ .refused = missing(id) };
    if (closing.open(ledger, stored.*)) |refused| return .{ .refused = refused };
    if (ledger.projects.touchesArchived(stored.*)) return .{ .refused = Refusal.rule("project.archived") };
    return .{ .done = id };
}

pub fn missing(id: ids.Id) Refusal {
    return Refusal.notFound("transaction.not_found").with("id", .{ .id = id });
}

// unwraps: 1
fn textRefusal(draft: Transaction) ?Refusal {
    const description = draft.description.?;
    if (description.len == 0) return Refusal.validation("transaction.description.required");
    if (draft.name) |name| {
        if (name.len == 0) return Refusal.validation("transaction.name.blank");
    }
    return check.lengths(draft.description, draft.name, draft.note);
}

fn planRefusal(ledger: *const Ledger, plan: Plan, legs: []const Leg) ?Refusal {
    if (!installments.installment_count.holds(plan.total)) {
        return Refusal.validation("transaction.installments.range").with("max", .{ .plain = installments.max });
    }
    if (plan.first < 1 or plan.first > plan.total) {
        return Refusal.validation("transaction.installments.first").with("max", .{ .plain = plan.total });
    }
    if (!isPurchase(legs)) return Refusal.rule("transaction.installments.splits");
    if (check.legsOf(&ledger.chart, legs)) |refused| return refused;
    const count: u32 = plan.total - plan.first + 1;
    if (legs[0].amount.cents < count) return Refusal.rule("transaction.installments.too_small").with("count", .{ .plain = count });
    return null;
}

/// One origin and one destination, without numbers.
pub fn isPurchase(legs: []const Leg) bool {
    if (legs.len != 2) return false;
    if (legs[0].installment != null or legs[1].installment != null) return false;
    return legs[0].direction != legs[1].direction;
}

fn bought(scratch: Allocator, spec: CreateSpec, plan: Plan, legs: []const Leg) Allocator.Error![]const Leg {
    const out: usize = @intFromBool(legs[0].direction != .outgoing);
    return installments.legs(scratch, .{
        .from = legs[out].account,
        .to = legs[1 - out].account,
        .amount = legs[out].amount,
        .total = plan.total,
        .first = plan.first,
        .source = spec.source,
    });
}

/// Legs typed with their numbers: a purchase in installments when the last number is past 1.
fn numbered(ledger: *const Ledger, scratch: Allocator, draft: *Transaction) Allocator.Error!?Refusal {
    var first: u16 = std.math.maxInt(u16);
    var last: u16 = 0;
    var count: usize = 0;
    var blank = false;
    for (draft.legs, 0..) |leg, i| {
        const number = leg.installment orelse {
            blank = true;
            continue;
        };
        first = @min(first, number);
        last = @max(last, number);
        count += @intFromBool(isFirst(draft.legs, i));
    }
    if (last <= 1) return null;
    if (installments.installment_count.over(last)) {
        return Refusal.validation("transaction.installments.range").with("max", .{ .plain = installments.max });
    }
    if (last - first >= count or blank) return Refusal.rule("transaction.installments.splits");
    draft.installments = last;
    return check.uneven(&ledger.chart, scratch, draft.legs, draft.legs);
}

/// Whether no leg before `at` has its number.
fn isFirst(legs: []const Leg, at: usize) bool {
    for (legs[0..at]) |leg| {
        if (leg.installment == legs[at].installment) return false;
    }
    return true;
}
