//! Driving port of the Extrato and of the dialog Lançar: the transactions, and the writes of one. The screens only know
//! this type; behind it are the local implementation (`standalone`) or, later, one that speaks HTTP (`client`). The
//! ids of the accounts are the ones of `ChartFacade`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const creation = @import("domain/ledger/create.zig");
const reversals = @import("domain/ledger/reversal.zig");
const updates = @import("domain/ledger/update.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const use_cases = @import("application/usecases/ledger_use_case.zig");

pub const Entries = use_cases.Entries;

pub const EntryFacade = struct {
    context: *anyopaque,
    list_fn: *const fn (context: *anyopaque, scratch: Allocator) anyerror!Entries,
    create_fn: *const fn (context: *anyopaque, scratch: Allocator, spec: creation.CreateSpec) anyerror!?Refusal,
    change_fn: *const fn (context: *anyopaque, scratch: Allocator, spec: updates.UpdateSpec) anyerror!?Refusal,
    reverse_fn: *const fn (context: *anyopaque, scratch: Allocator, spec: reversals.ReverseSpec) anyerror!?Refusal,
    remove_fn: *const fn (context: *anyopaque, id: Id) anyerror!?Refusal,

    /// The transactions as kept now, and the month closed. Valid until the next call.
    pub fn list(self: EntryFacade, scratch: Allocator) !Entries {
        return self.list_fn(self.context, scratch);
    }

    /// Each write answers the refusal of the rules, or null when it was kept.
    pub fn create(self: EntryFacade, scratch: Allocator, spec: creation.CreateSpec) !?Refusal {
        return self.create_fn(self.context, scratch, spec);
    }

    pub fn change(self: EntryFacade, scratch: Allocator, spec: updates.UpdateSpec) !?Refusal {
        return self.change_fn(self.context, scratch, spec);
    }

    pub fn reverse(self: EntryFacade, scratch: Allocator, spec: reversals.ReverseSpec) !?Refusal {
        return self.reverse_fn(self.context, scratch, spec);
    }

    pub fn remove(self: EntryFacade, id: Id) !?Refusal {
        return self.remove_fn(self.context, id);
    }
};
