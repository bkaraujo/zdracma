//! The invoices of cards over lines of cells of invented documents.
const std = @import("std");
const gpa = std.testing.allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const equalText = std.testing.expectEqualStrings;

const date = @import("domain/shared/date.zig");
const documents = @import("domain/importing/document.zig");
const btg = @import("infrastructure/importing/layout/btg_invoice.zig");
const santander = @import("infrastructure/importing/layout/santander_invoice.zig");
const layouts = @import("importing_layout_test.zig");
const page = layouts.page;

fn expectLine(line: documents.ParsedLine, day: date.Date, name: []const u8, amount: i64) !void {
    try equal(day, line.date);
    try equalText(name, line.name);
    try equal(amount, line.amount.cents);
}

const btg_summary = [_][]const u8{
    "318 Saldo fatura anterior e pagamentos|523 R$ 9,00",
    "318 Total a pagar|520 R$ 159,00",
};
const btg_top = [_][]const u8{
    "36 BTG Pactual|327 fatura de Janeiro de 2027 |450 cartão final 4321",
    "41 Período de compras: 10/12 até 09/01",
    "41 Vencimento: 15/01",
    "46 Total de compras e despesas|223 R$ 140,00",
    "38 Parcelamento de fatura|187 R$ 10,00",
    "38 Total de compras e despesas|187 R$ 145,00",
    "38 Total de créditos nacionais|187 -R$ 5,00",
};

test "reads an invoice of BTG in its two columns" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(btg_top ++ btg_summary ++ [_][]const u8{
        "38 Parcelamento de fatura|187 sem valor",
        "39 20 Dez|76 Mercado Inventado|241 R$ 60,00|311 05 Jan|348 Viagem Teste|507 US$ 10,00",
        "388 Cotação da moeda -|517 R$ 5,00",
        "388 Conversão para Real -|508 sem valor",
        "388 Conversão para Real -|508 R$ 50,00",
        "388 Conversão para Real -|508 R$ 77,00",
        "39 05 Out|76 Loja Teste (3/10)|241 R$ 30,00",
        "40 30 Dez|77 Pagamento de fatura|226 - R$ 99,00",
        "39 02 Jan|76 Parcelamento da compra (x/y)|241 R$ 10,00",
        "39 02 Jan|76 Parênteses (só)|241 R$ 0,00",
        "39 03 Jan|76 Sem valor",
        "39 03 Xyz|76 Mês errado|241 R$ 1,00",
        "39 31 Fev|76 Dia errado|241 R$ 1,00",
        "39 aa Jan|76 Sem dia|241 R$ 1,00",
        "39 04 Jan|76 Nunca convertida|241 US$ 1,00",
        "388 Conversão para Real -|508 R$ 66,00",
    }));
    try expect(try btg.accepts(a, lines));
    const document = (try btg.parse(a, lines)).?;
    try equal(documents.Kind.invoice, document.kind);
    try equalText("4321", &document.account.?);
    try equal(date.Date{ .year = 2026, .month = 12, .day = 10 }, document.from);
    try equal(date.Date{ .year = 2027, .month = 1, .day = 9 }, document.closing.?);
    try equal(date.Date{ .year = 2027, .month = 1, .day = 15 }, document.due.?);
    try equal(@as(i64, -15000), document.declared.cents);
    try equal(@as(i64, -15000), document.total().cents);
    try equal(5, document.lines.len);
    try expectLine(document.lines[0], .{ .year = 2026, .month = 12, .day = 20 }, "Mercado Inventado", -6000);
    try expectLine(document.lines[1], .{ .year = 2026, .month = 12, .day = 5 }, "Loja Teste (3/10)", -3000);
    try expectLine(document.lines[4], .{ .year = 2027, .month = 1, .day = 5 }, "Viagem Teste", -5000);
}

test "refuses an invoice of BTG that lacks a piece" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const month = "36 fatura de Março de 2027";
    const due = "41 Vencimento: 15/03";
    const period = "41 Período de compras: 10/02 até 09/03";
    const before = "318 Saldo fatura anterior e pagamentos|523 R$ 0,00";
    const total = "318 Total a pagar|520 R$ 1,00";
    for ([_][]const []const u8{
        &.{ due, period, before, total },
        &.{ "36 fatura de Março de ano", due, period, before, total },
        &.{ month, period, before, total },
        &.{ month, "41 Vencimento: 1", period, before, total },
        &.{ month, "41 Vencimento: nunca", period, before, total },
        &.{ month, due, before, total },
        &.{ month, due, "41 Período de compras: 10/02", before, total },
        &.{ month, due, "41 Período de compras: 10/02 ate 09/03", before, total },
        &.{ month, due, "41 Período de compras: 10/02 até xx/03", before, total },
        &.{ month, due, "41 Período de compras: xx/02 até 09/03", before, total },
        &.{ month, due, period, total },
        &.{ month, due, period, before },
        &.{ month, due, period, before, "318 Total a pagar|520 muito" },
    }) |case| try expect(try btg.parse(a, try page(a, case)) == null);
    const bare = try page(a, &.{ month, due, period, before, total });
    try expect((try btg.parse(a, bare)).?.account == null);
}

const santander_top = [_][]const u8{
    "19 compras e pagamentos realizados",
    "19 até 09/12.",
    "313 Total a Pagar|412 Vencimento",
    "401 16/12/2026",
    "19 SANTANDER",
    "14 Detalhamento da Fatura",
    "9 Fulano de Teste -|100 1234 XXXX XXXX 8765",
};
const santander_summary = [_][]const u8{
    "32 (+) Total Despesas/Débitos no Brasil|199 100,00",
    "32 nada|326 (+) Total Despesas/Débitos no Exterior|504 5,00|533 1,00",
    "32 (-) Total de créditos|213 2,00",
};

test "reads an invoice of Santander in its two columns" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(santander_top ++ santander_summary ++ [_][]const u8{
        "52 IOF antes de tudo|212 9,00",
        "17 9|33 10/10|52 Loja Inventada|168 02/03|208 50,00|311 9|327 07/12|346 Outra Loja|505 50,00",
        "33 05/12|52 PAGAMENTO DE FATURA|197 -99,00",
        "33 06/12|52 Estorno Teste|208 -2,00",
        "52 IOF DESPESA NO EXTERIOR|212 5,00",
        "52 IOF sem valor",
        "52 aviso|212 1,00",
        "33 08/12|52 Sem valor",
    }));
    try expect(try santander.accepts(a, lines));
    const document = (try santander.parse(a, lines)).?;
    try equalText("8765", &document.account.?);
    try equal(date.Date{ .year = 2026, .month = 11, .day = 10 }, document.from);
    try equal(date.Date{ .year = 2026, .month = 12, .day = 9 }, document.closing.?);
    try equal(@as(i64, -10300), document.declared.cents);
    try equal(@as(i64, -10300), document.total().cents);
    try equal(4, document.lines.len);
    try expectLine(document.lines[0], .{ .year = 2026, .month = 11, .day = 10 }, "Loja Inventada (02/03)", -5000);
    try expectLine(document.lines[1], .{ .year = 2026, .month = 12, .day = 6 }, "Estorno Teste", 200);
    try expectLine(document.lines[2], .{ .year = 2026, .month = 12, .day = 6 }, "IOF DESPESA NO EXTERIOR", -500);
    try expectLine(document.lines[3], .{ .year = 2026, .month = 12, .day = 7 }, "Outra Loja", -5000);
}

test "refuses an invoice of Santander that lacks a piece" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const closing = "19 realizados até 09/12.";
    const due = [_][]const u8{ "412 Vencimento", "401 16/12/2026" };
    const home = santander_summary[0];
    const abroad = santander_summary[1];
    const credits = santander_summary[2];
    for ([_][]const []const u8{
        &.{ closing, home, abroad, credits },
        &.{ closing, "412 Vencimento", "401 1234567890", home, abroad, credits },
        &.{ due[0], due[1], home, abroad, credits },
        &.{ "19 uma frase qualquer.", "19 até xx/12.", "19 até 09/12", "19 ate 09/12.", due[0], due[1], home, abroad, credits },
        &.{ closing, due[0], due[1], abroad, credits },
        &.{ closing, due[0], due[1], home, credits },
        &.{ closing, due[0], due[1], home, abroad },
        &.{ closing, due[0], due[1], home, abroad, "32 (-) Total de créditos|213 nada" },
    }) |case| try expect(try santander.parse(a, try page(a, case)) == null);
    const bare = try page(a, &.{ closing, due[0], due[1], home, abroad, credits });
    try expect((try santander.parse(a, bare)).?.account == null);
}

test "puts an installment in its month, never after the closing" {
    const closing: date.Date = .{ .year = 2027, .month = 1, .day = 9 };
    const purchase: date.Date = .{ .year = 2027, .month = 1, .day = 5 };

    const invoices = @import("infrastructure/importing/bank/invoice.zig");
    try equal(date.Date{ .year = 2027, .month = 1, .day = 5 }, invoices.fallsOn(purchase, 0, closing));
    // Brought forward: it keeps the day written.
    try equal(purchase, invoices.fallsOn(purchase, 2, closing));
    const old: date.Date = .{ .year = 2026, .month = 12, .day = 5 };
    try equal(date.Date{ .year = 2027, .month = 1, .day = 5 }, invoices.fallsOn(old, 14, closing));
    try equal(@as(u8, 2), invoices.installment("02/10"));
    try equal(@as(u8, 1), invoices.installment("2 de 10"));
}

test "finds the right column of Santander wherever it starts" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(santander_top ++ santander_summary ++ [_][]const u8{
        "39 05/12|58 Loja da Esquerda|201 50,00|320 06/12|338 Loja da Direita|495 50,00",
        "320 07/12|338 Outra da Direita|495 3,00",
    }));
    const document = (try santander.parse(a, lines)).?;
    try equal(3, document.lines.len);
    try equal(@as(i64, -10300), document.total().cents);
}

test "leaves the right column of Santander alone when no entry starts there" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const entry = "39 05/12|58 Loja Inventada|201 103,00";
    const lines = try page(a, &(santander_top ++ santander_summary ++ [_][]const u8{entry}));
    const document = (try santander.parse(a, lines)).?;
    try equal(1, document.lines.len);
}
