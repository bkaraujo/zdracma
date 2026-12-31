//! Which item each leg of a transaction is on. A row (account and memo) is linked, in all its installments; reversals
//! and refunds follow the leg they undo.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const model = @import("domain/ledger/transaction.zig");
const Leg = model.Leg;
const Transaction = model.Transaction;
const stores = @import("domain/projects/store.zig");
const Item = stores.Item;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const money = @import("domain/shared.zig").money;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// Where a row goes: `on` an item that exists (without one it is refused), or on a new one.
pub const Link = union(enum) {
    on: struct { project: Id, item: ?Id },
    /// A new item, made from the legs of the same project and memo; `id` is that of the item.
    fresh: struct { project: Id, id: Id },
};

/// The legs of the purchase with this account and memo, in every installment, and where they go.
pub const Row = struct { account: Id, memo: ?[]const u8 = null, link: Link };

/// The transaction with its legs on the items, and the items made on the way.
pub const Linked = struct { transaction: Transaction, items: []const Item };

/// A transaction being linked: `legs` is a copy, whose items `place` fills in.
const Draft = struct {
    ledger: *const Ledger,
    a: Allocator,
    transaction: Transaction,
    rows: []const Row,
    legs: []Leg,
    items: std.ArrayList(Item) = .empty,
    /// The memo of the rows of each item made.
    memos: std.ArrayList(?[]const u8) = .empty,
};

/// Rows left out are without project.
pub fn link(ledger: *const Ledger, a: Allocator, transaction: Transaction, rows: []const Row) Allocator.Error!refusals.Outcome(Linked) {
    var draft: Draft = .{ .ledger = ledger, .a = a, .transaction = transaction, .rows = rows, .legs = try a.dupe(Leg, transaction.legs) };
    for (draft.legs, 0..) |*leg, i| {
        if (leg.kind != .purchase) continue;
        leg.item = null;
        const row = rowOf(rows, leg.*) orelse continue;
        if (try place(&draft, i, row.link)) |refused| return .{ .refused = refused };
    }
    follow(draft.legs);
    var result = transaction;
    result.legs = draft.legs;
    return .{ .done = .{ .transaction = result, .items = draft.items.items } };
}

fn rowOf(rows: []const Row, leg: Leg) ?Row {
    for (rows) |row| {
        if (ids.eql(row.account, leg.account) and sameMemo(row.memo, leg.memo)) return row;
    }
    return null;
}

fn sameMemo(a: ?[]const u8, b: ?[]const u8) bool {
    return std.mem.eql(u8, a orelse "", b orelse "");
}

fn place(draft: *Draft, at: usize, wanted: Link) Allocator.Error!?Refusal {
    switch (wanted) {
        .on => |on| {
            if (openRefusal(draft.ledger, on.project)) |refused| return refused;
            const id = on.item orelse return Refusal.rule("transaction.item.required").at(at);
            if (!ofProject(draft.ledger, id, on.project)) return Refusal.rule("transaction.item.project").at(at);
            draft.legs[at].item = id;
            return null;
        },
        .fresh => |fresh| {
            if (openRefusal(draft.ledger, fresh.project)) |refused| return refused;
            return make(draft, at, fresh.project, fresh.id);
        },
    }
}

/// A project that is there and not archived.
fn openRefusal(ledger: *const Ledger, project: Id) ?Refusal {
    const projects = @import("domain/projects/project.zig");
    if (!ledger.projects.projects.contains(project)) return projects.missing(project);
    return if (ledger.projects.isArchived(project)) projects.archived(project) else null;
}

fn ofProject(ledger: *const Ledger, item: Id, project: Id) bool {
    const found = ledger.projects.items.get(item) orelse return false;
    return ids.eql(found.project, project);
}

/// Puts the leg on the new item of its project and memo, making it the first time.
fn make(draft: *Draft, at: usize, project: Id, id: Id) Allocator.Error!?Refusal {
    const memo = draft.legs[at].memo;
    for (draft.items.items, draft.memos.items) |made, of| {
        if (!ids.eql(made.project, project) or !sameMemo(of, memo)) continue;
        draft.legs[at].item = made.id;
        return null;
    }
    const spent = try spentBy(draft, project, memo);
    const main = spent.account orelse return Refusal.rule("project.item.no_expense").at(at);
    if (!spent.total.isPositive()) return Refusal.rule("project.item.no_expense").at(at);
    const text = memo orelse draft.transaction.shown();
    try draft.memos.append(draft.a, memo);
    try draft.items.append(draft.a, .{ .id = id, .project = project, .account = main, .description = text, .expected = spent.total });
    draft.legs[at].item = id;
    return null;
}

/// What a new item spends in all, and the account that spends the most; null when none is of expense.
const Spent = struct { total: money.Money = .zero, account: ?Id = null };

/// What the rows of the new item spend, and the account that spends the most.
fn spentBy(draft: *const Draft, project: Id, memo: ?[]const u8) Allocator.Error!Spent {
    var by_account: std.array_hash_map.Auto(Id, money.Money) = .empty;
    const expenses = try draft.ledger.chart.expenses(draft.a);
    for (draft.transaction.legs) |leg| {
        if (!entersItem(draft, leg, project, memo) or !contains(expenses, leg.account)) continue;
        const slot = try by_account.getOrPutValue(draft.a, leg.account, .zero);
        slot.value_ptr.* = slot.value_ptr.plus(if (leg.direction == .incoming) leg.amount else leg.amount.negated());
    }
    var result: Spent = .{};
    var greatest: money.Money = .of(std.math.minInt(i64));
    for (by_account.keys(), by_account.values()) |account, amount| {
        result.total = result.total.plus(amount);
        if (amount.order(greatest) == .gt) {
            result.account = account;
            greatest = amount;
        }
    }
    return result;
}

fn entersItem(draft: *const Draft, leg: Leg, project: Id, memo: ?[]const u8) bool {
    if (leg.kind != .purchase or !sameMemo(leg.memo, memo)) return false;
    const row = rowOf(draft.rows, leg) orelse return false;
    return switch (row.link) {
        .fresh => |fresh| ids.eql(fresh.project, project),
        .on => false,
    };
}

fn contains(list: []const Id, id: Id) bool {
    for (list) |each| {
        if (ids.eql(each, id)) return true;
    }
    return false;
}

/// Reversals and refunds are on the item of the leg of the purchase they undo; one whose leg is not there any more, as
/// when its memo changed, stays where it is.
pub fn follow(legs: []Leg) void {
    for (legs) |*leg| {
        if (leg.kind == .purchase) continue;
        const leg_undone = undone(legs, leg.*) orelse continue;
        leg.item = leg_undone.item;
    }
}

fn undone(legs: []const Leg, leg: Leg) ?Leg {
    for (legs) |other| {
        if (other.kind != .purchase or !ids.eql(other.account, leg.account) or !sameMemo(other.memo, leg.memo)) continue;
        if (leg.installment == null or leg.installment == other.installment) return other;
    }
    return null;
}
