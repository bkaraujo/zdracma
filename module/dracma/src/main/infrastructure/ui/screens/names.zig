//! The words of the interface for the domain's kinds.
const std = @import("std");

const kind = @import("domain/ledger/kind.zig");
const messages = @import("domain/shared/messages.zig");

/// The name of each type of account, as the chart and the form of an account show it.
pub const types = std.enums.EnumArray(kind.Type, []const u8).init(.{
    .bank = messages.text("shell.type.bank"),
    .cash = messages.text("shell.type.cash"),
    .credit = messages.text("shell.type.credit"),
    .broker = messages.text("shell.type.broker"),
    .asset = messages.text("shell.type.asset"),
    .liability = messages.text("shell.type.liability"),
    .equity = messages.text("shell.type.equity"),
    .expense = messages.text("shell.type.expense"),
    .income = messages.text("shell.type.income"),
});

/// The roots, as the chart shows them.
pub const roots = @import("application/usecases/entries_use_case.zig").root_names;
