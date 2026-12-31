//! The statement of the accounts of a scope in a period, built from the ledger.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const periods = @import("domain/ledger/period.zig");
const types = @import("domain/ledger/statement/types.zig");
const Line = types.Line;
const Statement = types.Statement;
const Transaction = @import("domain/ledger/transaction/types.zig").Transaction;
const Ledger = @import("domain/ledger/types.zig").Ledger;
const Id = @import("domain/shared.zig").id.Id;
const Outcome = @import("domain/shared.zig").refusal.Outcome;

pub fn month(ledger: *const Ledger, a: Allocator, account: Id, m: date.YearMonth) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, try a.dupe(Id, &.{account}), .{ .first = date.first(m), .last = date.last(m) });
}

pub fn year(ledger: *const Ledger, a: Allocator, account: Id, y: u16) Allocator.Error!Outcome(Statement) {
    const months: date.Months = .ofYear(y);
    return build(ledger, a, try a.dupe(Id, &.{account}), months.days());
}

/// The month of every account of `scope` together; refused when one has no statement, or there is none.
pub fn scoped(ledger: *const Ledger, a: Allocator, scope: []const Id, m: date.YearMonth) Allocator.Error!Outcome(Statement) {
    return build(ledger, a, try a.dupe(Id, scope), .{ .first = date.first(m), .last = date.last(m) });
}

fn build(ledger: *const Ledger, a: Allocator, scope: []const Id, range: date.Range) Allocator.Error!Outcome(Statement) {
    if (scope.len == 0) return .{ .refused = .rule("statement.not_allowed") };
    for (scope) |account| {
        const found = ledger.chart.find(account);

        const kind = @import("domain/ledger/kind.zig");
        const lists = if (found) |present| kind.flags(present.type).statement else false;
        if (!lists) return .{ .refused = .rule("statement.not_allowed") };
    }
    const members = try periods.membersOf(a, &ledger.chart, scope);
    const opening = periods.openingOf(ledger, &members, range.first);
    return .{ .done = .{
        .account = scope[0],
        .scope = scope,
        .members = members,
        .first = range.first,
        .last = range.last,
        .opening = opening.realized,
        .pending = opening.planned,
        .lines = try linesOf(ledger, a, &members, range),
    } };
}

/// The latest day of purchase first, then the last written.
fn linesOf(ledger: *const Ledger, a: Allocator, members: *const periods.Members, range: date.Range) Allocator.Error![]const Line {
    var result: std.ArrayList(Line) = .empty;
    for (ledger.transactions.all()) |*transaction| {
        if (!touchesAny(transaction.*, members)) continue;
        const legs = try periods.legs(a, transaction.*, range);
        if (legs.len > 0) try result.append(a, .{ .tx = transaction, .legs = legs });
    }
    std.mem.sort(Line, result.items, {}, newer);
    return result.items;
}

fn touchesAny(transaction: Transaction, members: *const periods.Members) bool {
    for (transaction.legs) |leg| {
        if (members.contains(leg.account)) return true;
    }
    return false;
}

fn newer(context: void, a: Line, b: Line) bool {
    const queries = @import("domain/ledger/transaction/queries.zig");
    return queries.newer(context, a.tx.*, b.tx.*);
}
