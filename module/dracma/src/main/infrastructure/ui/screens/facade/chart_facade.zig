//! Driving port of the Plano de contas screen: everything the screen asks, in one place. The screen only knows this type;
//! behind it are the local implementation (`standalone`, `server`) or one that speaks HTTP (`client`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const chart_edit = @import("domain/ledger/chart_edit.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const use_cases = @import("application/usecases/ledger_use_case.zig");

pub const Entry = use_cases.ChartEntry;
pub const Spec = chart_edit.CreateSpec;

pub const ChartFacade = struct {
    context: *anyopaque,
    list_fn: *const fn (context: *anyopaque, scratch: Allocator) anyerror![]const Entry,
    create_fn: *const fn (context: *anyopaque, scratch: Allocator, spec: Spec) anyerror!?Refusal,
    change_fn: *const fn (context: *anyopaque, scratch: Allocator, spec: Spec) anyerror!?Refusal,
    freeze_fn: *const fn (context: *anyopaque, id: Id, inactive: bool) anyerror!?Refusal,
    remove_fn: *const fn (context: *anyopaque, scratch: Allocator, id: Id) anyerror!?Refusal,

    /// The chart as kept now, each root followed by its descendants. The result lives in `scratch`.
    pub fn list(self: ChartFacade, scratch: Allocator) ![]const Entry {
        return self.list_fn(self.context, scratch);
    }

    /// Each write answers the refusal of the rules, or null when it was kept.
    pub fn create(self: ChartFacade, scratch: Allocator, spec: Spec) !?Refusal {
        return self.create_fn(self.context, scratch, spec);
    }

    pub fn change(self: ChartFacade, scratch: Allocator, spec: Spec) !?Refusal {
        return self.change_fn(self.context, scratch, spec);
    }

    pub fn freeze(self: ChartFacade, id: Id, inactive: bool) !?Refusal {
        return self.freeze_fn(self.context, id, inactive);
    }

    /// With its subaccounts.
    pub fn remove(self: ChartFacade, scratch: Allocator, id: Id) !?Refusal {
        return self.remove_fn(self.context, scratch, id);
    }
};
