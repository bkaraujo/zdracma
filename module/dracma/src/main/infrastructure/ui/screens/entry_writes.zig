//! The writes of a transaction from the screens, into the book. What comes back is the refusal to show, or null when it
//! was written.
const std = @import("std");

const creation = @import("domain/ledger/create.zig");
const reversals = @import("domain/ledger/reversal.zig");
const updates = @import("domain/ledger/update.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const actions = @import("infrastructure/ui/shell/actions.zig");

pub fn create(context: *Context, spec: creation.CreateSpec) !?Refusal {
    return actions.createTransaction(context.book, context.scratch, spec);
}

pub fn change(context: *Context, spec: updates.UpdateSpec) !?Refusal {
    return actions.changeTransaction(context.book, context.scratch, spec);
}

pub fn reverse(context: *Context, spec: reversals.ReverseSpec) !?Refusal {
    return actions.reverseTransaction(context.book, context.scratch, spec);
}

pub fn remove(context: *Context, id: Id) !?Refusal {
    return actions.deleteTransaction(context.book, context.scratch, id);
}
