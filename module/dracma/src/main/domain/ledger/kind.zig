//! Account natures and types, with the flags of `V1__account.sql` of the Java.
const std = @import("std");

pub const Nature = enum { finance, accounting };

/// In the order of the Java (`num_order`).
pub const Type = enum { bank, cash, credit, broker, asset, liability, equity, expense, income };

pub const Flags = struct {
    nature: Nature = .accounting,
    statement: bool = false,
    reversed: bool = false,
    balance_sheet: bool = false,
    default_statement: bool = false,
    evolution: bool = false,
    revenue: bool = false,
};

const finance: Flags = .{ .nature = .finance, .statement = true };
const balance: Flags = .{ .balance_sheet = true };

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
