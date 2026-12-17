//! The words of the interface for the domain's kinds.
const std = @import("std");

const kind = @import("domain/accounting/kind.zig");

pub const types = std.enums.EnumArray(kind.Type, []const u8).init(.{
    .bank = "Conta bancária",
    .cash = "Dinheiro",
    .credit = "Cartão de crédito",
    .broker = "Corretora",
    .asset = "Ativo",
    .liability = "Passivo",
    .equity = "Patrimônio líquido",
    .expense = "Despesa",
    .income = "Receita",
});

/// The roots, as the chart shows them.
pub const roots = std.enums.EnumArray(kind.Type, []const u8).init(.{
    .bank = "",
    .cash = "",
    .credit = "",
    .broker = "",
    .asset = "Ativo",
    .liability = "Passivo",
    .equity = "Patrimônio líquido",
    .expense = "Despesas",
    .income = "Receitas",
});
