//! Applying the events of accounts. There is no refusing: the rules of convergence settle what diverged.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const rules = @import("domain/importing/rule.zig");
const chart_edit = @import("domain/ledger.zig").chart.edit;
const charts = @import("domain/ledger.zig").chart;
const Account = charts.Account;
const removal = @import("domain/ledger.zig").chart.removal;
const replicas = @import("domain/replication/replica.zig");
const Replica = replicas.Replica;
const ids = @import("domain/shared.zig").id;

pub fn created(replica: *Replica, account: Account) Allocator.Error!void {
    if (replica.deleted.contains(account.id)) return;
    if (account.parent) |parent| {
        if (replica.ledger.chart.find(parent) == null) return;
    }
    try replica.ledger.chart.put(account);
}

/// A parent that is gone or would make a cycle is not taken; the rest of the change is.
pub fn changed(replica: *Replica, account: Account) Allocator.Error!void {
    const chart = &replica.ledger.chart;
    const stored = chart.find(account.id) orelse return;
    var result = account;
    if (!hangs(chart, account)) result.parent = stored.parent;
    try chart.put(result);
}

fn hangs(chart: *const charts.Chart, account: Account) bool {
    const parent = account.parent orelse return false;
    return chart.find(parent) != null and !chart.within(parent, account.id);
}

pub fn frozen(replica: *Replica, spec: chart_edit.Inactivation) Allocator.Error!void {
    const stored = replica.ledger.chart.find(spec.id) orelse return;
    var result = stored.*;
    result.inactive = spec.inactive;
    try replica.ledger.chart.put(result);
}

/// What is planned for an account that is gone follows its redirect, or is dropped.
pub fn budgeted(replica: *Replica, scratch: Allocator, budget: budgets.Budget) Allocator.Error!void {
    var kept: std.ArrayList(budgets.Item) = .empty;
    for (budget.items) |item| {
        var moved = item;
        moved.account = replica.redirected(item.account);
        if (budgets.plans(&replica.ledger.chart, moved.account)) try kept.append(scratch, moved);
    }
    try replica.ledger.budgets.put(.{ .year = budget.year, .items = kept.items });
}

/// The category of a rule follows the redirect of an account that is gone, or is dropped; so is a rule left with nothing.
pub fn ruled(replica: *Replica, rule: rules.Rule) Allocator.Error!void {
    if (replica.deleted.contains(rule.id)) return;
    var moved = rule;
    if (rule.category) |category| {
        const into = replica.redirected(category);
        moved.category = if (replica.ledger.chart.find(into) != null) into else null;
    }
    if (moved.empty()) return replica.ledger.rules.remove(rule.id);
    try replica.ledger.rules.put(moved);
}

pub fn ruleDeleted(replica: *Replica, id: ids.Id) Allocator.Error!void {
    try replica.remember(&replica.deleted, id);
    replica.ledger.rules.remove(id);
}

/// Excludes the subtree, moving its legs; what has no destination goes to the queue of conflicts.
pub fn deleted(replica: *Replica, scratch: Allocator, spec: removal.Deletion) Allocator.Error!void {
    const chart = &replica.ledger.chart;
    if (chart.find(spec.account) == null) return;
    const into = destination(replica, spec);
    const subtree = try chart.subtree(scratch, spec.account);
    for (subtree) |id| {
        try replica.remember(&replica.deleted, id);
        if (into) |target| try replica.redirects.put(replica.arena.allocator(), id, target);
    }
    if (into == null) try hold(replica, scratch, spec.account);
    try removal.apply(&replica.ledger, scratch, .{ .account = spec.account, .rebase = into });
}

/// Where the legs go now: null when there is none, or it is gone or goes too.
fn destination(replica: *const Replica, spec: removal.Deletion) ?ids.Id {
    const into = replica.redirected(spec.rebase orelse return null);
    if (replica.ledger.chart.find(into) == null) return null;
    return if (replica.ledger.chart.within(into, spec.account)) null else into;
}

fn hold(replica: *Replica, scratch: Allocator, account: ids.Id) Allocator.Error!void {
    const transactions = &replica.ledger.transactions;
    var gone: std.ArrayList(ids.Id) = .empty;
    for (transactions.all()) |transaction| {
        for (transaction.legs) |leg| {
            if (!replica.ledger.chart.within(leg.account, account)) continue;
            try replica.held.put(transaction);
            try gone.append(scratch, transaction.id);
            break;
        }
    }
    for (gone.items) |id| transactions.remove(id);
}
