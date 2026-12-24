// imports: 16
//! Whether an event can be applied to a ledger as it is: the rules of the domain on the state each payload leaves,
//! whoever made it. The screens decide a change through the use cases, which already keep these rules; this is for what
//! comes from outside, as a change a client sends to the server: it is checked here before it is applied, one payload
//! after another, so that one may lean on what the ones before it made. Null when the payload can be applied.
const std = @import("std");
const Allocator = std.mem.Allocator;

const rules = @import("domain/importing/rule.zig");
const charts = @import("domain/ledger/chart.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const closing = @import("domain/ledger/closing.zig");
const model = @import("domain/ledger/transaction.zig");
const items = @import("domain/projects/item.zig");
const projects = @import("domain/projects/project.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// What only a new ledger or a snapshot carries, never a change.
pub const not_a_change = Refusal.validation("ledger.change.invalid");

/// One prong for each kind of event.
// complexity: 23
pub fn check(replica: *const replicas.Replica, scratch: Allocator, payload: events.Payload) Allocator.Error!?Refusal {
    const ledger = &replica.ledger;
    const chart = &ledger.chart;
    const store = &ledger.projects;

    const budgets = @import("domain/budget/budget.zig");
    const creation = @import("domain/ledger/create.zig");
    const removal = @import("domain/ledger/removal.zig");
    return switch (payload) {
        .ledger_created, .transaction_held => not_a_change,
        .account_created => |account| if (chart.find(account.id) != null) Refusal.rule("account.exists") else refusalOf(
            try chart_edit.create(chart, scratch, specOf(account)),
        ),
        .account_changed => |account| refusalOf(try chart_edit.update(chart, scratch, specOf(account))),
        .account_frozen => |spec| refusalOf(chart_edit.inactivate(chart, spec.id, spec.inactive)),
        .account_deleted => |spec| refusalOf(removal.delete(ledger, spec)),
        .transaction_written => |transaction| try written(replica, scratch, transaction),
        .transaction_deleted => |spec| refusalOf(creation.delete(ledger, spec.id)),
        .conflict_discarded => |spec| if (replica.held.find(spec.id) != null) null else creation.missing(spec.id),
        .ledger_closed => |spec| closing.periodRefusal(spec.period),
        .budget_saved => |budget| refusalOf(budgets.save(chart, budget)),
        .project_saved => |project| try projectRefusal(store, scratch, project),
        .project_deleted => |spec| refusalOf(projects.delete(store, spec.id)),
        .project_archived => |spec| archivedRefusal(store, spec),
        .group_saved => |group| refusalOf(try projects.saveGroup(store, scratch, group.id, group.name)),
        .group_deleted => |spec| refusalOf(projects.deleteGroup(store, spec.id)),
        .item_saved => |item| try itemRefusal(replica, scratch, item),
        .item_deleted => |spec| refusalOf(items.delete(ledger, spec.id)),
        .rule_saved => |rule| refusalOf(try rules.save(&ledger.rules, chart, scratch, ruleSpec(rule))),
        .rule_deleted => |spec| refusalOf(rules.delete(&ledger.rules, spec.id)),
    };
}

fn archivedRefusal(store: anytype, spec: @import("domain/projects/store.zig").Archiving) ?Refusal {
    return refusalOf(if (spec.on) |on| projects.archive(store, spec.project, on) else projects.reopen(store, spec.project));
}

fn ruleSpec(rule: rules.Rule) rules.Spec {
    return .{ .id = rule.id, .prefix = rule.prefix, .category = rule.category };
}

fn refusalOf(outcome: anytype) ?Refusal {
    return switch (outcome) {
        .done => null,
        .refused => |refused| refused,
    };
}

fn specOf(account: charts.Account) chart_edit.CreateSpec {
    return .{
        .id = account.id,
        .name = account.name,
        .type = account.type,
        .parent = account.parent,
        .closing_day = account.closing_day,
        .due_day = account.due_day,
    };
}

fn projectRefusal(store: anytype, scratch: Allocator, project: @import("domain/projects/store.zig").Project) Allocator.Error!?Refusal {
    if (refusalOf(try projects.save(store, scratch, project.id, project.name))) |refused| return refused;
    const group = project.group orelse return null;
    return if (store.groups.contains(group)) null else projects.missingGroup(group);
}

fn itemRefusal(replica: *const replicas.Replica, scratch: Allocator, item: @import("domain/projects/store.zig").Item) Allocator.Error!?Refusal {
    const spec: items.Spec = .{
        .id = item.id,
        .project = item.project,
        .account = item.account,
        .description = item.description,
        .expected = item.expected,
    };
    const ledger = &replica.ledger;
    const stored = ledger.projects.items.get(item.id) orelse return refusalOf(try items.create(ledger, scratch, spec));
    if (!std.mem.eql(u8, &stored.project, &item.project)) return Refusal.rule("project.item.project.fixed");
    return refusalOf(try items.update(ledger, scratch, spec));
}

/// A transaction as it would be written: its texts, its legs on accounts and items that exist, with values, each
/// installment balanced, and nothing it moves, or moved, in the month closed or in an archived project.
fn written(replica: *const replicas.Replica, scratch: Allocator, transaction: model.Transaction) Allocator.Error!?Refusal {
    const ledger = &replica.ledger;
    if (transaction.shown().len == 0) return Refusal.validation("transaction.description.required");

    const legs_check = @import("domain/ledger/check.zig");
    if (legs_check.lengths(transaction.description, transaction.name, transaction.note)) |refused| return refused;
    if (transaction.legs.len < 2) return Refusal.rule("transaction.splits.min");
    for (transaction.legs) |leg| {
        if (ledger.chart.find(leg.account) == null) return Refusal.notFound("account.not_found").with("id", .{ .id = leg.account });
        if (legs_check.value(leg.amount)) |refused| return refused;
        const item = leg.item orelse continue;
        if (!ledger.projects.items.contains(item)) return items.missing(item);
    }
    if (legs_check.memos(transaction.legs)) |refused| return refused;
    if (closing.daysRefusal(transaction)) |refused| return refused;
    for (transaction.legs) |leg| {
        if (legs_check.balance(&ledger.chart, try legs_check.numbered(scratch, transaction.legs, leg.number()))) |refused| return refused;
    }
    if (ledger.projects.touchesArchived(transaction)) return Refusal.rule("project.archived");

    const stored = ledger.transactions.find(transaction.id) orelse return closing.allowCreate(ledger, transaction);
    if (ledger.projects.touchesArchived(stored.*)) return Refusal.rule("project.archived");
    return closing.allowSent(ledger, scratch, stored.*, transaction);
}
