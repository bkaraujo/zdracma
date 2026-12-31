//! The accounts read from the database into the `Chart` of the domain: the five roots are the accounts without a parent,
//! one of each root type.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const kind = @import("domain/ledger/kind.zig");
const Id = @import("domain/shared.zig").id.Id;

/// `BadRoots`: the accounts without a parent are not five, one of each root type.
pub const Error = error{BadRoots} || Allocator.Error;

/// `accounts` in the order of first write; the chart copies the names.
pub fn assemble(gpa: Allocator, accounts: []const charts.Account) Error!charts.Chart {
    var chart: charts.Chart = try .init(gpa, try rootsOf(accounts));
    errdefer chart.deinit();
    for (accounts) |account| try chart.put(account);
    return chart;
}

/// The five roots, in the order of the root types: the accounts without a parent, one of each.
pub fn rootsOf(accounts: []const charts.Account) error{BadRoots}![kind.roots.len]Id {
    var roots: [kind.roots.len]?Id = @splat(null);
    for (accounts) |account| {
        if (account.parent != null) continue;
        const at = std.mem.indexOfScalar(kind.Type, &kind.roots, account.type) orelse return error.BadRoots;
        if (roots[at] != null) return error.BadRoots;
        roots[at] = account.id;
    }
    var found: [kind.roots.len]Id = undefined;
    for (&found, roots) |*id, root| id.* = root orelse return error.BadRoots;
    return found;
}
