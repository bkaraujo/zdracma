//! Decides and writes a transaction with its items.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const types = @import("domain/projects/entry/types.zig");
const Outcome = types.Outcome;
const Spec = types.Spec;
const links = @import("domain/projects/link.zig");

/// Only decides; `apply` writes.
pub fn entry(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!Outcome {
    const creation = @import("domain/ledger.zig").transaction.creation;
    const edition = @import("domain/ledger.zig").transaction.update;
    const decided = switch (spec.change) {
        .create => |created| try creation.create(ledger, a, created),
        .update => |updated| try edition.update(ledger, a, updated),
    };
    const transaction = switch (decided) {
        .refused => |refused| return .{ .refused = refused },
        .done => |done| done,
    };
    const linked = switch (try links.link(ledger, a, transaction, spec.rows)) {
        .refused => |refused| return .{ .refused = refused },
        .done => |done| done,
    };

    const closing = @import("domain/ledger.zig").closing;
    if (ledger.transactions.find(transaction.id)) |stored| {
        if (try closing.itemsRefusal(ledger, a, stored.*, linked.transaction)) |refused| return .{ .refused = refused };
    }
    return .{ .done = linked };
}

pub fn apply(ledger: *Ledger, linked: links.Linked) Allocator.Error!void {
    for (linked.items) |item| try ledger.projects.putItem(item);
    try ledger.transactions.put(linked.transaction);
}
