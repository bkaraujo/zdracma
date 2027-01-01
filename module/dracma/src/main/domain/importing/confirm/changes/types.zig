//! The types of `importing/confirm/changes`.
const std = @import("std");

const charts = @import("domain/ledger.zig").chart;
const model = @import("domain/ledger.zig").transaction;
const rules = @import("domain/ledger.zig").rules;
const stores = @import("domain/ledger.zig").projects;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What was decided and not written yet, by id, so that a later line replaces what an earlier one did.
pub const Changes = struct {
    /// The card, when the invoice told its days.
    account: ?charts.Account = null,
    transactions: std.array_hash_map.Auto(Id, model.Transaction) = .empty,
    items: std.ArrayList(stores.Item) = .empty,
    rules: std.array_hash_map.Auto(Id, rules.Rule) = .empty,
};
