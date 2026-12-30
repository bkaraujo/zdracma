//! Account natures and types, with the flags of `V1__account.sql` of the Java.
const std = @import("std");

/// `finance` is an account that holds money or a card; `accounting`, one of the types of the five roots.
pub const Nature = enum { finance, accounting };

/// In the order of the Java (`num_order`).
pub const Type = enum { bank, cash, credit, broker, asset, liability, equity, expense, income };

/// What the type of an account decides about it.
pub const Flags = struct {
    nature: Nature = .accounting,
    /// Has a statement, so it takes imported documents.
    statement: bool = false,
    /// Its balance is outgoing less incoming.
    reversed: bool = false,
    /// Of the assets and liabilities.
    balance_sheet: bool = false,
    /// In the statement while the user has not chosen the accounts.
    default_statement: bool = false,
    /// Of income or expense: in the report of evolution, and the only ones a budget plans.
    evolution: bool = false,
    /// Tells income from expense.
    revenue: bool = false,
};

/// The flags of the types of money, but the bank's.
const finance: Flags = .{ .nature = .finance, .statement = true };
/// The flags of assets and liabilities.
const balance: Flags = .{ .balance_sheet = true };

/// The flags of each type, by its position in `Type`.
const table = std.enums.directEnumArray(Type, Flags, 0, .{
    .bank = .{ .nature = .finance, .statement = true, .default_statement = true },
    .cash = finance,
    .credit = finance,
    .broker = finance,
    .asset = balance,
    .liability = balance,
    .equity = .{ .reversed = true },
    .expense = .{ .evolution = true },
    .income = .{ .reversed = true, .evolution = true, .revenue = true },
});

pub fn flags(t: Type) Flags {
    return table[@intFromEnum(t)];
}

/// The code of each type, by its position in `Type`.
const codes = std.enums.directEnumArray(Type, []const u8, 0, .{
    .bank = "BANK",
    .cash = "CASH",
    .credit = "CREDIT",
    .broker = "BROKER",
    .asset = "ASSET",
    .liability = "LIABILITY",
    .equity = "EQUITY",
    .expense = "EXPENSE",
    .income = "INCOME",
});

/// `BANK`…; the label of the type is of the interface.
pub fn code(t: Type) []const u8 {
    return codes[@intFromEnum(t)];
}

/// The type a code names (`BANK`…); null when no type has it.
pub fn fromCode(text: []const u8) ?Type {
    for (std.enums.values(Type)) |t| {
        if (std.mem.eql(u8, code(t), text)) return t;
    }
    return null;
}

/// Types of the five roots of a ledger, in their order.
pub const roots = [_]Type{ .asset, .liability, .equity, .income, .expense };
