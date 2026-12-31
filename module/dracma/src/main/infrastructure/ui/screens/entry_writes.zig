//! The writes of a transaction from the screens, into the book. What comes back is the refusal to show, or null when it
//! was written.
const std = @import("std");

const creation = @import("domain/ledger.zig").transaction.creation;
const reversals = @import("domain/ledger.zig").transaction.reversal;
const updates = @import("domain/ledger.zig").transaction.update;
const Id = @import("domain/shared.zig").id.Id;
const Refusal = @import("domain/shared.zig").refusal.Refusal;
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

/// The number of installments typed: 1 is in one go, more is a plan the ledger takes; null for anything else.
pub fn installments(typed: []const u8) ?u16 {
    const text = std.mem.trim(u8, typed, " ");
    const value = std.fmt.parseInt(u16, text, 10) catch return null;
    const plans = @import("domain/ledger/installments.zig");
    return if (value == 1 or plans.installment_count.holds(value)) value else null;
}

/// The words for a number `installments` does not take.
pub fn badInstallments(context: *const Context) ![]const u8 {
    const plans = @import("domain/ledger/installments.zig");
    const messages = @import("domain/shared.zig").messages;
    const most: u32 = plans.installment_count.max;
    return messages.fill(context.scratch, "entry.ui.installments.invalid", &.{.{ .name = "max", .value = .{ .plain = most } }});
}
