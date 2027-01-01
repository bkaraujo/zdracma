// imports: 16
//! Whether an event can be applied to a ledger as it is: the rules of the domain on the state each payload leaves,
//! whoever made it. The screens decide a change through the use cases, which already keep these rules; this is for what
//! comes from outside, as a change a client sends to the server: it is checked here before it is applied, one payload
//! after another, so that one may lean on what the ones before it made. What comes back is the payload as the rules write
//! it (its texts clean, what an edit never changes as stored), not as it was sent.
const std = @import("std");
const Allocator = std.mem.Allocator;

const rules = @import("domain/importing.zig").rule;
const chart_edit = @import("domain/ledger.zig").chart.edit;
const charts = @import("domain/ledger.zig").chart;
const closing = @import("domain/ledger.zig").closing;
const legs_check = @import("domain/ledger.zig").transaction.check;
const model = @import("domain/ledger.zig").transaction;
const items = @import("domain/projects.zig").item;
const projects = @import("domain/projects.zig").project;
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

const Outcome = refusals.Outcome(events.Payload);

/// What only a new ledger or a snapshot carries, never a change.
pub const not_a_change = Refusal.validation("ledger.change.invalid");

/// The days and months first: the rules of the domain take them as the screens give them, always in their range.
pub fn check(replica: *const replicas.Replica, scratch: Allocator, payload: events.Payload) Allocator.Error!Outcome {
    return if (dated(payload)) decide(replica, scratch, payload) else .{ .refused = not_a_change };
}

/// Whether the days of a card (1 to 31) and the months of a budget (1 to 12) exist.
fn dated(payload: events.Payload) bool {
    switch (payload) {
        .account_created, .account_changed => |account| return within(account.closing_day, 31) and within(account.due_day, 31),
        .budget_saved => |budget| for (budget.items) |item| {
            if (!within(item.month, 12)) return false;
        },
        else => {},
    }
    return true;
}

fn within(value: ?u8, last: u8) bool {
    const found = value orelse return true;
    return found >= 1 and found <= last;
}

/// One prong for each kind of event.
// complexity: 23
fn decide(replica: *const replicas.Replica, scratch: Allocator, payload: events.Payload) Allocator.Error!Outcome {
    const ledger = &replica.ledger;
    const chart = &ledger.chart;
    const store = &ledger.projects;

    const budgets = @import("domain/budget.zig");
    const creation = @import("domain/ledger.zig").transaction.creation;
    const removal = @import("domain/ledger.zig").chart.removal;
    return switch (payload) {
        .ledger_created, .transaction_held => .{ .refused = not_a_change },
        .account_created => |account| if (chart.find(account.id) != null) .{ .refused = .rule("account.exists") } else decided(
            .account_created,
            try chart_edit.create(chart, scratch, specOf(account)),
        ),
        .account_changed => |account| decided(.account_changed, try chart_edit.update(chart, scratch, specOf(account))),
        .account_frozen => |spec| decided(.account_frozen, chart_edit.inactivate(chart, spec.id, spec.inactive)),
        .account_deleted => |spec| decided(.account_deleted, removal.delete(ledger, spec)),
        .transaction_written => |transaction| try written(replica, scratch, transaction),
        .transaction_deleted => |spec| kept(payload, refusalOf(creation.delete(ledger, spec.id))),
        .conflict_discarded => |spec| kept(payload, if (replica.held.find(spec.id) != null) null else creation.missing(spec.id)),
        .ledger_closed => |spec| kept(payload, closing.periodRefusal(spec.period)),
        .budget_saved => |budget| decided(.budget_saved, budgets.save(chart, ledger.budgets.get(budget.year).items, budget)),
        .project_saved => |project| try projectOf(store, scratch, project),
        .project_deleted => |spec| kept(payload, refusalOf(projects.delete(store, spec.id))),
        .project_archived => |spec| kept(payload, archivedRefusal(store, spec)),
        .group_saved => |group| decided(.group_saved, try projects.saveGroup(store, scratch, group.id, group.name)),
        .group_deleted => |spec| kept(payload, refusalOf(projects.deleteGroup(store, spec.id))),
        .item_saved => |item| try itemOf(replica, scratch, item),
        .item_deleted => |spec| kept(payload, refusalOf(items.delete(ledger, spec.id))),
        .rule_saved => |rule| try ruleOf(ledger, scratch, rule),
        .rule_deleted => |spec| kept(payload, refusalOf(rules.delete(&ledger.rules, spec.id))),
    };
}

/// What a rule of the domain decided, as the payload of `tag`.
fn decided(comptime tag: std.meta.Tag(events.Payload), outcome: anytype) Outcome {
    return switch (outcome) {
        .done => |value| .{ .done = @unionInit(events.Payload, @tagName(tag), value) },
        .refused => |refused| .{ .refused = refused },
    };
}

/// The payload as it was sent, when it is not refused.
fn kept(payload: events.Payload, refused: ?Refusal) Outcome {
    return if (refused) |found| .{ .refused = found } else .{ .done = payload };
}

fn refusalOf(outcome: anytype) ?Refusal {
    return switch (outcome) {
        .done => null,
        .refused => |refused| refused,
    };
}

fn archivedRefusal(store: anytype, spec: @import("domain/ledger.zig").projects.Archiving) ?Refusal {
    return refusalOf(if (spec.on) |on| projects.archive(store, spec.project, on) else projects.reopen(store, spec.project));
}

/// The uses are those sent: an import counts them there.
fn ruleOf(ledger: anytype, scratch: Allocator, sent: @import("domain/ledger.zig").rules.Rule) Allocator.Error!Outcome {
    const spec: rules.Spec = .{
        .id = sent.id,
        .prefix = sent.prefix,
        .category = sent.category,
        .description = sent.description,
        .note = sent.note,
    };
    var outcome = try rules.save(&ledger.rules, &ledger.chart, scratch, spec);
    if (outcome == .done) outcome.done.uses = sent.uses;
    return decided(.rule_saved, outcome);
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

fn projectOf(store: anytype, scratch: Allocator, sent: @import("domain/ledger.zig").projects.Project) Allocator.Error!Outcome {
    var outcome = try projects.save(store, scratch, sent.id, sent.name);
    if (outcome == .done) {
        outcome.done.group = sent.group;
        if (sent.group) |group| if (!store.groups.contains(group)) return .{ .refused = projects.missingGroup(group) };
    }
    return decided(.project_saved, outcome);
}

fn itemOf(replica: *const replicas.Replica, scratch: Allocator, sent: @import("domain/ledger.zig").projects.Item) Allocator.Error!Outcome {
    const spec: items.Spec = .{
        .id = sent.id,
        .project = sent.project,
        .account = sent.account,
        .description = sent.description,
        .expected = sent.expected,
    };
    const ledger = &replica.ledger;
    const stored = ledger.projects.items.get(sent.id) orelse return decided(.item_saved, try items.create(ledger, scratch, spec));
    if (!std.mem.eql(u8, &stored.project, &sent.project)) return .{ .refused = .rule("project.item.project.fixed") };
    return decided(.item_saved, try items.update(ledger, scratch, spec));
}

/// The transaction with its texts as the use cases write them. A text that is already stored stays as it is: one written
/// before, by the Java, is no change when it is only sent back.
fn cleaned(ledger: anytype, scratch: Allocator, sent: model.Transaction) Allocator.Error!model.Transaction {
    const nothing: model.Transaction = .{ .id = sent.id, .date = sent.date, .legs = &.{} };
    const stored = if (ledger.transactions.find(sent.id)) |found| found.* else nothing;
    var result = sent;
    result.name = try cleanText(scratch, stored.name, sent.name);
    result.description = try cleanText(scratch, stored.description, sent.description);
    result.note = try cleanText(scratch, stored.note, sent.note);
    const legs = try scratch.dupe(model.Leg, sent.legs);
    for (legs) |*leg| leg.memo = try cleanText(scratch, memoOf(stored, leg.memo), leg.memo);
    result.legs = legs;
    return result;
}

fn cleanText(scratch: Allocator, stored: ?[]const u8, sent: ?[]const u8) Allocator.Error!?[]const u8 {
    if (std.mem.eql(u8, stored orelse "", sent orelse return null)) return sent;
    return legs_check.optional(scratch, sent);
}

/// The memo of a stored leg that is the one sent.
fn memoOf(stored: model.Transaction, sent: ?[]const u8) ?[]const u8 {
    for (stored.legs) |leg| {
        if (std.mem.eql(u8, leg.memo orelse continue, sent orelse return null)) return leg.memo;
    }
    return null;
}

/// A transaction as it would be written: its texts, its legs on accounts and items that exist, with values, each
/// installment balanced, and nothing it moves, or moved, in the month closed or in an archived project. How many legs and
/// installments first: what comes after works on each one.
fn written(replica: *const replicas.Replica, scratch: Allocator, sent: model.Transaction) Allocator.Error!Outcome {
    if (legs_check.count(sent.legs)) |refused| return .{ .refused = refused };

    const installments = @import("domain/ledger.zig").installment;
    if (sent.installments == 0 or installments.installment_count.over(sent.installments)) {
        return .{ .refused = Refusal.validation("transaction.installments.range").with("max", .{ .plain = installments.max }) };
    }
    const transaction = try cleaned(&replica.ledger, scratch, sent);
    return kept(.{ .transaction_written = transaction }, try writtenRefusal(replica, scratch, transaction));
}

/// More is given back than was paid.
const refund_over = Refusal.rule("transaction.refund.over");
/// A refund says no item: the dash stands for the name it lacks.
const refund_nameless = Refusal.rule("transaction.refund.item").with("item", .{ .text = "—" });

/// No installment past the last one, each leg with the number and the due day its kind has, and each one balanced.
fn installmentRefusal(chart: *const charts.Chart, scratch: Allocator, transaction: model.Transaction) Allocator.Error!?Refusal {
    for (transaction.legs) |leg| {
        if (leg.number() > transaction.installments or !shaped(leg)) return Refusal.rule("transaction.installments.splits");
    }
    return legs_check.balances(chart, scratch, transaction.legs);
}

/// What the database takes: a purchase in installments has number and due day or neither, what undoes it has a due
/// day, and what is given back has no number.
fn shaped(leg: model.Leg) bool {
    if (leg.installment) |number| if (number == 0) return false;
    return switch (leg.kind) {
        .purchase => (leg.installment == null) == (leg.due == null),
        .reversal => leg.due != null,
        .refund => leg.installment == null and leg.due != null,
    };
}

fn writtenRefusal(replica: *const replicas.Replica, scratch: Allocator, transaction: model.Transaction) Allocator.Error!?Refusal {
    const ledger = &replica.ledger;
    if (transaction.shown().len == 0) return Refusal.validation("transaction.description.required");
    if (legs_check.lengths(transaction.description, transaction.name, transaction.note)) |refused| return refused;
    for (transaction.legs) |leg| {
        if (ledger.chart.find(leg.account) == null) return Refusal.notFound("account.not_found").with("id", .{ .id = leg.account });
        if (legs_check.value(leg.amount)) |refused| return refused;
        const item = leg.item orelse continue;
        if (!ledger.projects.items.contains(item)) return items.missing(item);
    }
    if (legs_check.memos(transaction.legs)) |refused| return refused;
    if (closing.daysRefusal(transaction)) |refused| return refused;
    if (try installmentRefusal(&ledger.chart, scratch, transaction)) |refused| return refused;
    if (ledger.projects.touchesArchived(transaction)) return Refusal.rule("project.archived");

    const stored = ledger.transactions.find(transaction.id) orelse {
        return refundRefusal(transaction, null) orelse closing.allowCreate(ledger, transaction);
    };
    if (refundRefusal(transaction, stored)) |refused| return refused;
    if (ledger.projects.touchesArchived(stored.*)) return Refusal.rule("project.archived");
    return closing.allowSent(ledger, scratch, stored.*, transaction);
}

/// What is given back says its item and is no more than was paid; one already written so may still change.
fn refundRefusal(transaction: model.Transaction, stored: ?*const model.Transaction) ?Refusal {
    const over = if (stored) |found| found.overBack() else false;
    const nameless = if (stored) |found| found.namelessRefund() else false;
    if (transaction.overBack() and !over) return refund_over;
    return if (transaction.namelessRefund() and !nameless) refund_nameless else null;
}
