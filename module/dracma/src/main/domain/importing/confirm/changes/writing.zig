//! Writes what a confirmation decided.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/importing/confirm/changes/types.zig");
const Changes = types.Changes;
const ledgers = @import("domain/ledger.zig");

/// Writes what was decided.
pub fn apply(ledger: *ledgers.Ledger, changes: Changes) Allocator.Error!void {
    if (changes.account) |account| try ledger.chart.put(account);
    for (changes.items.items) |item| try ledger.projects.putItem(item);
    for (changes.transactions.values()) |transaction| try ledger.transactions.put(transaction);
    for (changes.rules.values()) |rule| try ledger.rules.put(rule);
}
