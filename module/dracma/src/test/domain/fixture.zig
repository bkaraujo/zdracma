//! A ledger with invented accounts, and ids that repeat from one run to the next.
const std = @import("std");

const charts = @import("domain/ledger/chart.zig");
const kind = @import("domain/ledger/kind.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;

pub fn id(n: u32) Id {
    var result: Id = @splat(0);
    std.mem.writeInt(u32, result[12..16], n, .big);
    return result;
}

pub const asset = id(1);
pub const liability = id(2);
pub const equity = id(3);
pub const income = id(4);
pub const expense = id(5);
pub const banks = id(10);
pub const bank_a = id(11);
pub const bank_b = id(12);
pub const cards = id(20);
pub const card = id(21);
pub const housing = id(30);
pub const market = id(31);
pub const rent = id(32);
pub const leisure = id(40);
pub const games = id(41);
pub const work = id(50);
pub const salary = id(51);

const Entry = struct { id: Id, parent: Id, type: kind.Type, name: []const u8 };

const entries = [_]Entry{
    .{ .id = banks, .parent = asset, .type = .asset, .name = "Contas Bancárias" },
    .{ .id = bank_a, .parent = banks, .type = .bank, .name = "Banco A" },
    .{ .id = bank_b, .parent = banks, .type = .bank, .name = "Banco B" },
    .{ .id = cards, .parent = liability, .type = .liability, .name = "Cartões de Crédito" },
    .{ .id = card, .parent = cards, .type = .credit, .name = "BTG" },
    .{ .id = housing, .parent = expense, .type = .expense, .name = "Moradia" },
    .{ .id = market, .parent = housing, .type = .expense, .name = "Supermercado" },
    .{ .id = rent, .parent = housing, .type = .expense, .name = "Aluguel" },
    .{ .id = leisure, .parent = expense, .type = .expense, .name = "Lazer" },
    .{ .id = games, .parent = leisure, .type = .expense, .name = "Jogos" },
    .{ .id = work, .parent = income, .type = .income, .name = "Trabalho" },
    .{ .id = salary, .parent = work, .type = .income, .name = "Salário" },
};

pub fn chart(gpa: std.mem.Allocator) !charts.Chart {
    var result: charts.Chart = try .init(gpa, .{ asset, liability, equity, income, expense });
    errdefer result.deinit();
    try fill(&result);
    return result;
}

pub fn ledger(gpa: std.mem.Allocator) !ledgers.Ledger {
    var result: ledgers.Ledger = try .init(gpa, id(1000), .{ asset, liability, equity, income, expense });
    errdefer result.deinit();
    try fill(&result.chart);
    return result;
}

fn fill(into: *charts.Chart) !void {
    for (entries) |entry| {
        try into.put(.{ .id = entry.id, .parent = entry.parent, .type = entry.type, .name = entry.name });
    }
}
