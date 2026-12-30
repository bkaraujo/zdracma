//! What a confirmation is going to write.
const std = @import("std");
const Allocator = std.mem.Allocator;

const rules = @import("domain/importing/rule.zig");
const charts = @import("domain/ledger/chart.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const model = @import("domain/ledger/transaction.zig");
const stores = @import("domain/projects/store.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;

/// What was decided and not written yet, by id, so that a later line replaces what an earlier one did.
pub const Changes = struct {
    /// The card, when the invoice told its days.
    account: ?charts.Account = null,
    transactions: std.array_hash_map.Auto(Id, model.Transaction) = .empty,
    items: std.ArrayList(stores.Item) = .empty,
    rules: std.array_hash_map.Auto(Id, rules.Rule) = .empty,
};

/// Writes what was decided.
pub fn apply(ledger: *ledgers.Ledger, changes: Changes) Allocator.Error!void {
    if (changes.account) |account| try ledger.chart.put(account);
    for (changes.items.items) |item| try ledger.projects.putItem(item);
    for (changes.transactions.values()) |transaction| try ledger.transactions.put(transaction);
    for (changes.rules.values()) |rule| try ledger.rules.put(rule);
}
