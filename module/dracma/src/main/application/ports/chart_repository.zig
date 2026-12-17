//! Driven port: where the chart of accounts of the owner is kept. The adapter (a database, memory) is given by whoever
//! builds the application.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const LoadFn = *const fn (context: *anyopaque, gpa: Allocator) anyerror!charts.Chart;
pub const SaveFn = *const fn (context: *anyopaque, account: charts.Account) anyerror!void;
pub const RemoveFn = *const fn (context: *anyopaque, id: Id) anyerror!void;
pub const UsesFn = *const fn (context: *anyopaque, id: Id) anyerror!u64;

pub const ChartRepository = struct {
    context: *anyopaque,
    load_fn: LoadFn,
    save_fn: SaveFn,
    remove_fn: RemoveFn,
    uses_fn: UsesFn,

    /// The chart as kept now; the caller owns it.
    pub fn load(self: ChartRepository, gpa: Allocator) !charts.Chart {
        return self.load_fn(self.context, gpa);
    }

    /// Writes the account: new, or the one of the same id changed.
    pub fn save(self: ChartRepository, account: charts.Account) !void {
        return self.save_fn(self.context, account);
    }

    pub fn remove(self: ChartRepository, id: Id) !void {
        return self.remove_fn(self.context, id);
    }

    /// How many entries, budgets, rules and items point at the account.
    pub fn uses(self: ChartRepository, id: Id) !u64 {
        return self.uses_fn(self.context, id);
    }
};
