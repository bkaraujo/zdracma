//! Taking items out of a ledger: the legs on them are left without project.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Owner = @import("domain/ledger/projects/types.zig").Owner;
const model = @import("domain/ledger/transaction/types.zig");
const Ledger = @import("domain/ledger/types.zig").Ledger;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// Excludes the items of `gone` and takes the legs out of them.
pub fn remove(ledger: *Ledger, a: Allocator, gone: []const Id) Allocator.Error!void {
    for (gone) |id| _ = ledger.projects.items.orderedRemove(id);
    // By index: writing may move the list.
    for (0..ledger.transactions.all().len) |i| {
        const changed = try without(a, ledger.transactions.all()[i], gone) orelse continue;
        try ledger.transactions.put(changed);
    }
}

/// The items of a project, or of accounts that go.
pub fn of(ledger: *const Ledger, a: Allocator, owner: Owner) Allocator.Error![]const Id {
    var result: std.ArrayList(Id) = .empty;
    for (ledger.projects.items.values()) |item| {
        const owned = switch (owner) {
            .project => |project| ids.eql(item.project, project),
            .accounts => |accounts| has(accounts, item.account),
        };
        if (owned) try result.append(a, item.id);
    }
    return result.items;
}

/// `transaction` with the legs on any of `gone` out of it; null when none is.
pub fn without(a: Allocator, transaction: model.Transaction, gone: []const Id) Allocator.Error!?model.Transaction {
    const legs = try a.dupe(model.Leg, transaction.legs);
    var found = false;
    for (legs) |*leg| {
        const item = leg.item orelse continue;
        if (!has(gone, item)) continue;
        leg.item = null;
        found = true;
    }
    if (!found) return null;
    var result = transaction;
    result.legs = legs;
    return result;
}

fn has(list: []const Id, id: Id) bool {
    for (list) |each| {
        if (ids.eql(each, id)) return true;
    }
    return false;
}
