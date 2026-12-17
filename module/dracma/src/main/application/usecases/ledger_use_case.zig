//! Use cases of the ledger context (chart, transactions, installments, reversal, closing). Done: the closing and the chart.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const refusals = @import("domain/shared/refusal.zig");
const removals = @import("domain/ledger/removal.zig");
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;
const repositories = @import("application/ports/chart_repository.zig");

/// An account of the chart as the screen lists it: `depth` is 0 for a root.
pub const ChartEntry = struct { id: Id, parent: ?Id, name: []const u8, type: kind.Type, depth: u8, inactive: bool };

pub const LedgerUseCase = struct {
    ledger: *ledgers.Ledger,
    charts: repositories.ChartRepository,

    /// Closing another month moves the limit; null reopens.
    pub fn close(self: LedgerUseCase, period: ?date.YearMonth) void {
        self.ledger.close(period);
    }

    /// Replaces the chart of the ledger with the one the repository keeps.
    pub fn loadChart(self: LedgerUseCase, gpa: Allocator) !void {
        const loaded = try self.charts.load(gpa);
        self.ledger.chart.deinit();
        self.ledger.chart = loaded;
    }

    /// A new account, if the rules of the chart accept it; the refusal otherwise. Works on the chart loaded by `loadChart`.
    pub fn create(self: LedgerUseCase, scratch: Allocator, spec: chart_edit.CreateSpec) !?refusals.Refusal {
        return self.written(try chart_edit.create(&self.ledger.chart, scratch, spec));
    }

    /// The days of a card the spec does not give stay as they were.
    pub fn change(self: LedgerUseCase, scratch: Allocator, spec: chart_edit.UpdateSpec) !?refusals.Refusal {
        var kept = spec;
        if (self.ledger.chart.find(spec.id)) |stored| {
            kept.closing_day = spec.closing_day orelse stored.closing_day;
            kept.due_day = spec.due_day orelse stored.due_day;
        }
        return self.written(try chart_edit.update(&self.ledger.chart, scratch, kept));
    }

    /// Inactivates (or activates) the account.
    pub fn freeze(self: LedgerUseCase, id: Id, inactive: bool) !?refusals.Refusal {
        const done = switch (chart_edit.inactivate(&self.ledger.chart, id, inactive)) {
            .refused => |refused| return refused,
            .done => |found| found,
        };
        var account = self.ledger.chart.get(done.id).*;
        account.inactive = done.inactive;
        return self.written(.{ .done = account });
    }

    /// Excludes the account with its subaccounts, from the deepest up; an account that anything points at stays.
    pub fn remove(self: LedgerUseCase, scratch: Allocator, id: Id) !?refusals.Refusal {
        switch (removals.delete(self.ledger, .{ .account = id })) {
            .refused => |refused| return refused,
            .done => {},
        }
        const subtree = try self.ledger.chart.subtree(scratch, id);
        var in_use: u64 = 0;
        for (subtree) |each| in_use += try self.charts.uses(each);
        if (in_use > 0) return refusals.Refusal.rule("account.in_use").with("count", .{ .plain = @intCast(in_use) });
        var left = subtree.len;
        while (left > 0) : (left -= 1) {
            try self.charts.remove(subtree[left - 1]);
            self.ledger.chart.remove(subtree[left - 1]);
        }
        return null;
    }

    fn written(self: LedgerUseCase, outcome: refusals.Outcome(charts.Account)) !?refusals.Refusal {
        const account = switch (outcome) {
            .refused => |refused| return refused,
            .done => |found| found,
        };
        try self.ledger.chart.put(account);
        try self.charts.save(self.ledger.chart.get(account.id).*);
        return null;
    }

    /// The accounts in the order of the screen: each root followed by its descendants, in depth. The result lives in `scratch`.
    pub fn chart(self: LedgerUseCase, scratch: Allocator) ![]const ChartEntry {
        const tree = &self.ledger.chart;
        const order = try tree.ordered(scratch, try tree.rootIds(scratch));
        const entries = try scratch.alloc(ChartEntry, order.len);
        for (entries, order) |*entry, id| {
            const account = tree.get(id);
            const name = try scratch.dupe(u8, account.name);
            entry.* = .{
                .id = id,
                .parent = account.parent,
                .name = name,
                .type = account.type,
                .depth = depthOf(tree, account),
                .inactive = account.inactive,
            };
        }
        return entries;
    }
};

fn depthOf(tree: *const charts.Chart, account: *const charts.Account) u8 {
    var depth: u8 = 0;
    var up = tree.parentOf(account);
    while (up) |parent| : (up = tree.parentOf(parent)) depth += 1;
    return depth;
}
