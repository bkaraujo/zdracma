//! The ledger of Casa (`MemoryBackend`) with what the screens of the entries show, written through the API as a client
//! would: the accounts by `POST /changes`, and the transactions by Lançar (`POST /transactions`), but one, imported with
//! its bank's own name. December 2026 has a salary, the rent, a transfer between two banks, a planned purchase at the
//! market, the second installment of a notebook on the card and the last of glasses. Casa has projects: the kitchen,
//! with paint bought from the broker, a trip with no group, and a move archived.
const std = @import("std");

const Api = @import("api.zig").Api;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");

pub const asset: Id = @splat(11);
pub const liability: Id = @splat(12);
pub const income: Id = @splat(14);
pub const expense: Id = @splat(15);

pub const nubank: Id = @splat(21);
pub const carteira: Id = @splat(22);
pub const btg: Id = @splat(23);
pub const xp: Id = @splat(24);
pub const antigo: Id = @splat(25);
pub const moradia: Id = @splat(31);
pub const aluguel: Id = @splat(32);
pub const mercado: Id = @splat(33);
pub const salario: Id = @splat(34);
/// The transaction imported with its bank's name.
pub const imported: Id = @splat(41);
pub const casa_group: Id = @splat(51);
pub const cozinha: Id = @splat(52);
pub const viagem: Id = @splat(53);
pub const mudanca: Id = @splat(54);
pub const armario: Id = @splat(55);
pub const pintura: Id = @splat(56);

pub fn account(id: Id, name: []const u8, t: ledger_wire.Type, parent: Id) ledger_wire.Payload {
    return .{ .change = .{ .account_created = .{ .id = id, .name = name, .type = t, .parent = parent } } };
}

/// Days since 1970-01-01 of a day of `year`.
pub fn day(year: u16, month: u8, of: u8) i32 {
    const date = @import("domain/shared.zig").date;
    return date.serial(.{ .year = year, .month = month, .day = of });
}

/// Writes the accounts and the transactions, as Bruno (`token`).
pub fn seed(api: *Api, token: []const u8) !void {
    const accounts = [_]ledger_wire.Payload{
        account(nubank, "Nubank", .bank, asset),
        account(carteira, "Carteira", .cash, asset),
        account(btg, "Cartão BTG", .credit, liability),
        account(xp, "XP Investimentos", .broker, asset),
        account(antigo, "Banco Antigo", .bank, asset),
        account(moradia, "Moradia", .expense, expense),
        account(aluguel, "Aluguel", .expense, moradia),
        account(mercado, "Mercado", .expense, expense),
        account(salario, "Salário", .income, income),
        .{ .change = .{ .account_frozen = .{ .id = antigo, .inactive = true } } },
        .{ .change = .{ .group_saved = .{ .id = casa_group, .name = "Casa" } } },
        .{ .change = .{ .project_saved = .{ .id = cozinha, .name = "Reforma da cozinha", .group = casa_group } } },
        .{ .change = .{ .project_saved = .{ .id = viagem, .name = "Viagem" } } },
        .{ .change = .{ .project_saved = .{ .id = mudanca, .name = "Mudança", .group = casa_group } } },
        .{ .change = .{ .item_saved = .{ .id = armario, .project = cozinha, .account = aluguel, .description = "Armário", .expected = 500_000, .written = 1 } } },
        .{ .change = .{ .item_saved = .{ .id = pintura, .project = cozinha, .account = mercado, .description = "Pintura", .expected = 100_000, .written = 2 } } },
        .{ .change = .{ .transaction_written = .{
            .id = @splat(57),
            .description = "Tinta",
            .date = day(2026, 12, 8),
            .legs = &.{
                .{ .id = @splat(58), .account = xp, .direction = .outgoing, .amount = 30_000 },
                .{ .id = @splat(59), .account = mercado, .direction = .incoming, .amount = 30_000, .item = pintura },
            },
        } } },
        .{ .change = .{ .project_archived = .{ .project = mudanca, .on = day(2026, 11, 30) } } },
        .{ .change = .{ .transaction_written = .{
            .id = imported,
            .name = "PIX PADARIA",
            .description = "Café",
            .date = day(2026, 12, 2),
            .legs = &.{
                .{ .id = @splat(42), .account = nubank, .direction = .outgoing, .amount = 1250 },
                .{ .id = @splat(43), .account = mercado, .direction = .incoming, .amount = 1250 },
            },
        } } },
    };

    const memory = @import("../../application/memory_access.zig");
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);
    const kept = try api.call(.post, changes, token, try api.encoded(ledger_wire.Change{ .version = api.memory.version, .payloads = &accounts }));
    if (kept.status != .ok) return error.NotSeeded;

    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    const launches = [_]screen_wire.Launch{
        .{ .income = true, .description = "Salário de dezembro", .cents = 800_000, .day = day(2026, 12, 1), .realized = true, .account = nubank, .category = salario },
        .{ .description = "Aluguel", .cents = 150_000, .day = day(2026, 12, 5), .realized = true, .account = nubank, .category = aluguel },
        .{ .description = "Saque", .cents = 20_000, .day = day(2026, 12, 3), .realized = true, .account = nubank, .category = carteira },
        .{ .description = "Feira do mês", .note = "Planejada", .cents = 35_040, .day = day(2026, 12, 20), .account = carteira, .category = mercado },
        .{ .description = "Notebook", .cents = 300_000, .day = day(2026, 11, 10), .installments = 10, .realized = true, .account = btg, .category = mercado },
        .{ .description = "Óculos", .cents = 90_000, .day = day(2026, 9, 15), .installments = 4, .realized = true, .account = btg, .category = mercado },
    };
    const transactions = try api.route("/ledgers/{s}/transactions", memory.casa);
    for (launches) |launch| {
        const answered = try api.call(.post, transactions, token, try api.encoded(launch));
        if (answered.status != .ok) return error.NotSeeded;
    }
}
