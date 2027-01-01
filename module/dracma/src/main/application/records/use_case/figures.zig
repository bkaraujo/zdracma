//! The functions of `records/use_case`; the types name the ones that are their methods.
const std = @import("std");

const types = @import("application/records/use_case/types.zig");
const Spend = types.Spend;
const date = @import("commons/time.zig").date;
const stores = @import("domain/ledger.zig").projects;
const reports = @import("domain/projects.zig").report;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

pub fn balance(self: Spend) Money {
    return self.expected.minus(self.used);
}

/// What Plano de contas at the end of `day` reads of the ledger: the balances as the month of the day after begins, and
/// the transactions of that month up to `day` (none when it is the last of its month).
pub fn chartPart(day: date.Date) @import("application/ledger.zig").Part {
    const month = date.monthOf(date.addDays(day, 1));
    return .{ .totals = .{ .first = month, .last = month }, .listed = .{ .days = .{ .first = date.first(month), .last = day } } };
}

/// What Projetos reads of the ledger, all of them or one: the projects and the transactions on their items. Not the
/// totals, which are of the accounts and tell no item.
pub fn projectsPart(project: ?Id) @import("application/ledger.zig").Part {
    return .{ .projects = true, .listed = .{ .items = project } };
}

pub fn usedOf(lines: []const reports.Line) Money {
    var total: Money = .zero;
    for (lines) |line| total = total.plus(line.used);
    return total;
}

/// `used` of `expected` in hundredths of a percent; 0 when nothing is expected or used.
pub fn progressOf(used: Money, expected: Money) u32 {
    return @intCast(std.math.clamp(used.shareOf(expected), 0, std.math.maxInt(u32)));
}

/// Where the group of `group` is among `groups`; past them for none.
pub fn groupIndex(groups: []const stores.Group, group: ?Id) usize {
    const wanted = group orelse return groups.len;
    for (groups, 0..) |each, index| {
        if (ids.eql(each.id, wanted)) return index;
    }
    return groups.len;
}

/// A group right under Despesas, which the screens tell apart by color.
pub fn colorful(tree: anytype, account: anytype) bool {
    const parent = tree.parentOf(account) orelse return false;
    return parent.parent == null and account.type == .expense and tree.hasChildren(account.id);
}

pub fn depthOf(tree: anytype, account: anytype) u8 {
    var depth: u8 = 0;
    var each = account;
    while (tree.parentOf(each)) |parent| : (depth +|= 1) each = parent;
    return depth;
}

pub fn roomUnder(tree: anytype, account: anytype) bool {
    const chart_edit = @import("domain/ledger.zig").chart.edit;
    return chart_edit.hasRoom(tree, account);
}

/// A bit for each type of account `account` can hold.
pub fn holdsOf(tree: anytype, account: anytype) u32 {
    var result: u32 = 0;

    const chart_edit = @import("domain/ledger.zig").chart.edit;

    const kinds = @import("domain/ledger.zig").kind;
    for (std.enums.values(kinds.Type)) |t| {
        if (chart_edit.accepts(tree, account, t)) result |= @as(u32, 1) << @intFromEnum(t);
    }
    return result;
}
