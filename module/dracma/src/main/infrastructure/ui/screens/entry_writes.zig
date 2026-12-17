//! The writes of a transaction from the screens: through the facades when the screen reads their copy, else into the
//! book. What comes back is the refusal to show, or null when it was written.
const actions = @import("infrastructure/ui/shell/actions.zig");
const Context = @import("infrastructure/ui/screens/context.zig").Context;
const creation = @import("domain/ledger/create.zig");
const reversals = @import("domain/ledger/reversal.zig");
const updates = @import("domain/ledger/update.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

pub fn create(context: *Context, spec: creation.CreateSpec) !?Refusal {
    if (context.facade()) |mirror| return mirror.createTransaction(context.scratch, spec);
    return actions.createTransaction(context.book, context.scratch, spec);
}

pub fn change(context: *Context, spec: updates.UpdateSpec) !?Refusal {
    if (context.facade()) |mirror| return mirror.changeTransaction(context.scratch, spec);
    return actions.changeTransaction(context.book, context.scratch, spec);
}

pub fn reverse(context: *Context, spec: reversals.ReverseSpec) !?Refusal {
    if (context.facade()) |mirror| return mirror.reverseTransaction(context.scratch, spec);
    return actions.reverseTransaction(context.book, context.scratch, spec);
}

pub fn remove(context: *Context, id: Id) !?Refusal {
    if (context.facade()) |mirror| return mirror.removeTransaction(id);
    return actions.deleteTransaction(context.book, context.scratch, id);
}
