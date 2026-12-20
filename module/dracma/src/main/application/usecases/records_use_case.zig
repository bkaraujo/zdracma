// imports: 11
//! Use cases of the screens of the records (Plano de contas, and next Projetos and Orçamento) as the server computes
//! them: what each screen shows of the ledger comes ready, so that a client only draws it. The results live in
//! `scratch` and borrow from the ledger: valid until it changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const texts = @import("commons/text.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const kinds = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const periods = @import("domain/ledger/period.zig");
const date = @import("domain/shared/date.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Money = @import("domain/shared/money.zig").Money;
const entries = @import("application/usecases/entries_use_case.zig");

/// A row of Plano de contas: under its groups by `depth`, its type, its balance at the end of the day when it has a
/// statement, and the types of the accounts it can hold (a bit for each `kinds.Type`, none for an account of money).
pub const Row = struct {
    id: Id,
    name: []const u8,
    depth: u8,
    type: kinds.Type,
    root: bool,
    inactive: bool,
    groups: bool,
    balance: ?Money,
    holds: u32,
    /// 1 and up for the groups right under Despesas, which the screens tell apart by color; 0 for the others.
    color: u32,
};

/// The accounts of money under Ativo or Passivo: what they add up to, how many, and how many are inactive.
pub const Side = struct { total: Money = .zero, count: u32 = 0, inactive: u32 = 0 };

pub const Chart = struct {
    /// The day of the balances.
    day: date.Date,
    /// In the tree's order: the ones that have the search, and their groups.
    rows: []const Row,
    assets: Side,
    liabilities: Side,
};

pub const RecordsUseCase = struct {
    ledger: *const Ledger,

    /// Plano de contas: the tree, the balances of the accounts of money at the end of `day`, and their sums.
    pub fn chart(self: RecordsUseCase, scratch: Allocator, day: date.Date, search: []const u8) Allocator.Error!Chart {
        const tree = &self.ledger.chart;
        const all = try tree.ordered(scratch, try tree.rootIds(scratch));
        const shown = try self.shownOf(scratch, all, search);
        var result: Chart = .{ .day = day, .rows = &.{}, .assets = .{}, .liabilities = .{} };
        var rows: std.ArrayList(Row) = .empty;
        var colors: u32 = 0;
        const after = date.fromSerial(date.serial(day) + 1);
        for (all) |id| {
            const account = tree.get(id);
            const balance = try self.balanceOf(scratch, account, after);
            if (balance) |found| {
                const side = if (tree.rootOf(account).type == .asset) &result.assets else &result.liabilities;
                side.* = .{ .total = side.total.plus(found), .count = side.count + 1, .inactive = side.inactive + @intFromBool(account.inactive) };
            }
            const colored = colorful(tree, account);
            colors += @intFromBool(colored);
            if (!shown.contains(id)) continue;
            try rows.append(scratch, .{
                .id = id,
                .name = self.names().name(id),
                .depth = depthOf(tree, account),
                .type = account.type,
                .root = account.parent == null,
                .inactive = account.inactive,
                .groups = tree.hasChildren(id),
                .balance = balance,
                .holds = holdsOf(tree, account),
                .color = if (colored) colors else 0,
            });
        }
        result.rows = rows.items;
        return result;
    }

    fn names(self: RecordsUseCase) entries.EntriesUseCase {
        return .{ .ledger = self.ledger };
    }

    /// The accounts whose name has the search, and their groups; all of them without it.
    fn shownOf(self: RecordsUseCase, scratch: Allocator, all: []const Id, search: []const u8) Allocator.Error!std.AutoHashMapUnmanaged(Id, void) {
        const tree = &self.ledger.chart;
        const wanted = try texts.normalize(scratch, search);
        var shown: std.AutoHashMapUnmanaged(Id, void) = .empty;
        for (all) |id| {
            var account = tree.get(id);
            if (wanted.len > 0 and std.mem.indexOf(u8, try texts.normalize(scratch, self.names().name(id)), wanted) == null) continue;
            try shown.put(scratch, id, {});
            while (tree.parentOf(account)) |parent| : (account = parent) try shown.put(scratch, parent.id, {});
        }
        return shown;
    }

    /// For an account of money, what the legs of it and its subaccounts realized before `day`; none for the others.
    fn balanceOf(self: RecordsUseCase, scratch: Allocator, account: anytype, day: date.Date) Allocator.Error!?Money {
        if (kinds.flags(account.type).nature != .finance) return null;
        const members = try periods.membersOf(scratch, &self.ledger.chart, &.{account.id});
        return periods.openingOf(self.ledger, &members, day).realized;
    }
};

/// A group right under Despesas, which the screens tell apart by color.
fn colorful(tree: anytype, account: anytype) bool {
    const parent = tree.parentOf(account) orelse return false;
    return parent.parent == null and account.type == .expense and tree.hasChildren(account.id);
}

fn depthOf(tree: anytype, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (tree.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}

/// A bit for each type of account `account` can hold.
fn holdsOf(tree: anytype, account: anytype) u32 {
    var result: u32 = 0;
    for (std.enums.values(kinds.Type)) |t| {
        if (chart_edit.accepts(tree, account, t)) result |= @as(u32, 1) << @intFromEnum(t);
    }
    return result;
}
