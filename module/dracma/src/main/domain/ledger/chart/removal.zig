//! Excluding an account with its subaccounts, moving what its transactions move to another.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger/types.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusal = @import("domain/shared.zig").refusal;
const Refusal = refusal.Refusal;

/// The account to exclude and the one that takes its legs, which is required when there are transactions on it.
pub const Deletion = struct { account: Id, rebase: ?Id = null };

/// Only decides; `apply` excludes.
pub fn delete(ledger: *const Ledger, spec: Deletion) refusal.Outcome(Deletion) {
    const account = ledger.chart.find(spec.account) orelse return .{ .refused = missing(spec.account) };
    if (account.parent == null) return .{ .refused = Refusal.rule("account.root.not_deletable") };

    if (holdsArchived(ledger, spec.account)) return .{ .refused = Refusal.rule("project.archived") };

    const queries = @import("domain/ledger/transaction/queries.zig");
    const count = queries.count(ledger, spec.account);
    if (count == 0) return .{ .done = spec };
    const into = spec.rebase orelse return .{ .refused = Refusal.rule("account.rebase.required").with("count", .{ .plain = count }) };
    if (destinationRefusal(ledger, spec.account, into)) |refused| return .{ .refused = refused };
    if (closedRefusal(ledger, spec.account)) |refused| return .{ .refused = refused };
    if (opposes(ledger, spec.account, into)) return .{ .refused = Refusal.rule("account.rebase.repeated") };
    return .{ .done = spec };
}

/// Moves the legs, in place, and removes the accounts from the deepest up.
pub fn apply(ledger: *Ledger, scratch: Allocator, spec: Deletion) Allocator.Error!void {
    const subtree = try ledger.chart.subtree(scratch, spec.account);
    if (spec.rebase) |into| try rebase(ledger, scratch, spec.account, into);
    try ledger.budgets.rebase(scratch, subtree, planned(ledger, spec.rebase));

    const items = @import("domain/ledger/projects/items.zig");
    try items.remove(ledger, scratch, try items.of(ledger, scratch, .{ .accounts = subtree }));
    ledger.rules.removeCategories(subtree);
    var left = subtree.len;
    while (left > 0) {
        left -= 1;
        ledger.chart.remove(subtree[left]);
    }
}

fn rebase(ledger: *Ledger, scratch: Allocator, account: Id, into: Id) Allocator.Error!void {
    const model = @import("domain/ledger/transaction/types.zig");
    // By index: writing may move the list.
    for (0..ledger.transactions.all().len) |i| {
        const transaction = ledger.transactions.all()[i];
        const legs = try scratch.dupe(model.Leg, transaction.legs);
        var found = false;
        for (legs) |*leg| {
            if (!ledger.chart.within(leg.account, account)) continue;
            leg.account = into;
            found = true;
        }
        if (!found) continue;
        var updated = transaction;
        updated.legs = legs;
        try ledger.transactions.put(updated);
    }
}

/// The destination of what was planned, if it may be planned.
fn planned(ledger: *const Ledger, into: ?Id) ?Id {
    const target = into orelse return null;

    const budgets = @import("domain/ledger/budgets/planned.zig");
    return if (budgets.plans(&ledger.chart, target)) target else null;
}

fn destinationRefusal(ledger: *const Ledger, account: Id, into: Id) ?Refusal {
    const destination = ledger.chart.find(into) orelse return missing(into);
    if (ledger.chart.within(into, account)) return Refusal.rule("account.rebase.within");

    const kind = @import("domain/ledger/kind.zig");
    if (kind.flags(destination.type).nature == .finance or ledger.chart.hasChildren(into)) return Refusal.rule("account.rebase.not_ledger");
    if (ledger.chart.frozen(into)) return Refusal.rule("account.rebase.inactive");
    return null;
}

/// An item of an archived project would go with the account.
fn holdsArchived(ledger: *const Ledger, account: Id) bool {
    for (ledger.projects.items.values()) |item| {
        if (ledger.projects.isArchived(item.project) and ledger.chart.within(item.account, account)) return true;
    }
    return false;
}

/// Whether a purchase would leave and enter `into`: an account is never on both sides of a transaction.
fn opposes(ledger: *const Ledger, account: Id, into: Id) bool {
    for (ledger.transactions.all()) |transaction| {
        var moved = false;
        var sides: [2]bool = @splat(false);
        for (transaction.legs) |leg| {
            const goes = ledger.chart.within(leg.account, account);
            if (leg.kind != .purchase or !(goes or ids.eql(leg.account, into))) continue;
            moved = moved or goes;
            sides[@intFromEnum(leg.direction)] = true;
        }
        if (moved and sides[0] and sides[1]) return true;
    }
    return false;
}

fn closedRefusal(ledger: *const Ledger, account: Id) ?Refusal {
    const closing = @import("domain/ledger/closing.zig");
    for (ledger.transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!ledger.chart.within(leg.account, account)) continue;
            if (closing.openDay(ledger, transaction.effective(leg))) |refused| return refused;
        }
    }
    return null;
}

fn missing(id: Id) Refusal {
    return Refusal.notFound("account.not_found").with("id", .{ .id = id });
}
