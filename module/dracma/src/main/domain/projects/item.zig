//! The items of a project, and taking them out: the legs on them are left without project.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const projects = @import("domain/projects/project.zig");
const stores = @import("domain/projects/store.zig");
const Item = stores.Item;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Limit = @import("domain/shared/limit.zig").Limit;
const money = @import("domain/shared/money.zig");
const refusals = @import("domain/shared/refusal.zig");
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// The description of an item, in characters.
pub const item_description = Limit.of(.{ .id = "project.item.description", .min = 2, .max = 80 });
pub const description_min = item_description.min;
pub const description_max = item_description.max;

/// An item as it is asked for: `account` is one of expense, and `expected` what is to be spent on it.
pub const Spec = struct { id: Id, project: Id, account: Id, description: []const u8, expected: money.Money };

pub fn create(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!Outcome(Item) {
    if (try fieldsRefusal(ledger, a, spec)) |refused| return .{ .refused = refused };
    if (!ledger.projects.projects.contains(spec.project)) return .{ .refused = projects.missing(spec.project) };
    if (ledger.projects.isArchived(spec.project)) return .{ .refused = projects.archived(spec.project) };
    return .{ .done = built(spec) };
}

/// The project of an item never changes: that of `spec` is ignored.
pub fn update(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!Outcome(Item) {
    if (try fieldsRefusal(ledger, a, spec)) |refused| return .{ .refused = refused };
    const stored = ledger.projects.items.get(spec.id) orelse return .{ .refused = missing(spec.id) };
    if (ledger.projects.isArchived(stored.project)) return .{ .refused = projects.archived(stored.project) };
    var result = built(spec);
    result.project = stored.project;
    result.written = stored.written;
    return .{ .done = result };
}

pub fn delete(ledger: *const Ledger, id: Id) Outcome(Id) {
    if (refusalOf(ledger, id)) |refused| return .{ .refused = refused };
    return .{ .done = id };
}

/// The transaction `tx` with its legs out of the item; null when it has none there.
pub fn unlink(ledger: *const Ledger, a: Allocator, id: Id, tx: Id) Allocator.Error!Outcome(?model.Transaction) {
    if (refusalOf(ledger, id)) |refused| return .{ .refused = refused };
    const stored = ledger.transactions.find(tx) orelse return .{ .done = null };
    return .{ .done = try without(a, stored.*, &.{id}) };
}

/// Missing, or of an archived project.
fn refusalOf(ledger: *const Ledger, id: Id) ?Refusal {
    const stored = ledger.projects.items.get(id) orelse return missing(id);
    return if (ledger.projects.isArchived(stored.project)) projects.archived(stored.project) else null;
}

pub fn missing(id: Id) Refusal {
    return Refusal.notFound("project.item.not_found").with("id", .{ .id = id });
}

fn built(spec: Spec) Item {
    const description = texts.strip(spec.description);
    return .{ .id = spec.id, .project = spec.project, .account = spec.account, .description = description, .expected = spec.expected };
}

fn fieldsRefusal(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!?Refusal {
    if (descriptionRefusal(texts.strip(spec.description))) |refused| return refused;
    if (!spec.expected.isPositive()) return Refusal.validation("project.item.expected.invalid");
    if (spec.expected.order(money.max_leg) == .gt) return tooLarge();
    for (try ledger.chart.expenses(a)) |account| {
        if (ids.eql(account, spec.account)) return null;
    }
    return Refusal.rule("project.item.account.invalid");
}

fn tooLarge() Refusal {
    return Refusal.validation("project.item.expected.too_large").with("max", .{ .money = money.max_leg });
}

fn descriptionRefusal(description: []const u8) ?Refusal {
    if (description.len == 0) return Refusal.validation("project.item.description.required");
    const length = texts.length(description);
    if (item_description.under(length)) {
        return Refusal.validation("project.item.description.too_short").with("min", .{ .plain = description_min });
    }
    if (item_description.over(length)) {
        return Refusal.validation("project.item.description.too_long").with("max", .{ .plain = description_max });
    }
    return null;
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

/// Excludes the items of `gone` and takes the legs out of them.
pub fn remove(ledger: *Ledger, a: Allocator, gone: []const Id) Allocator.Error!void {
    for (gone) |id| _ = ledger.projects.items.orderedRemove(id);
    // By index: writing may move the list.
    for (0..ledger.transactions.all().len) |i| {
        const changed = try without(a, ledger.transactions.all()[i], gone) orelse continue;
        try ledger.transactions.put(changed);
    }
}

/// Whose items `of` looks for.
pub const Owner = union(enum) { project: Id, accounts: []const Id };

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

/// The project goes with its items.
pub fn removeProject(ledger: *Ledger, a: Allocator, project: Id) Allocator.Error!void {
    try remove(ledger, a, try of(ledger, a, .{ .project = project }));
    _ = ledger.projects.projects.orderedRemove(project);
}
