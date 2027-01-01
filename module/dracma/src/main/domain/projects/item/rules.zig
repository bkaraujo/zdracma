//! What may be done with the items of a project.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger.zig").transaction;
const stores = @import("domain/ledger.zig").projects;
const Item = stores.Item;
const types = @import("domain/projects/item/types.zig");
const Spec = types.Spec;
const projects = @import("domain/projects/project.zig");
const Limit = @import("domain/shared.zig").limit.Limit;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const refusals = @import("domain/shared.zig").refusal;
const Outcome = refusals.Outcome;
const Refusal = refusals.Refusal;

/// The description of an item, in characters.
pub const item_description = Limit.of(.{ .id = "project.item.description", .min = 2, .max = 80 });

pub const description_min = item_description.min;

pub const description_max = item_description.max;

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
    return .{ .done = try stores.without(a, stored.*, &.{id}) };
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

/// The project goes with its items.
pub fn removeProject(ledger: *Ledger, a: Allocator, project: Id) Allocator.Error!void {
    try stores.remove(ledger, a, try stores.of(ledger, a, .{ .project = project }));
    _ = ledger.projects.projects.orderedRemove(project);
}
