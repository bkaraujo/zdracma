//! The layouts of the banks over lines of cells of invented documents.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const cells = @import("commons/pdf/cells.zig");
const Line = cells.Line;
const documents = @import("domain/importing/document.zig");
const btg = @import("infrastructure/importing/layout/btg.zig");
const consolidated = @import("infrastructure/importing/layout/consolidated.zig");
const santander = @import("infrastructure/importing/layout/santander.zig");
const sicoob = @import("infrastructure/importing/layout/sicoob.zig");

/// Each line is cells apart by `|`, each one `left text`.
pub fn page(a: std.mem.Allocator, written: []const []const u8) ![]const Line {
    const lines = try a.alloc(Line, written.len);
    for (lines, written) |*line, source| {
        var found: std.ArrayList(cells.Cell) = .empty;
        var parts = std.mem.splitScalar(u8, source, '|');
        while (parts.next()) |part| {
            const space = std.mem.findScalar(u8, part, ' ').?;
            try found.append(a, .{ .left = try std.fmt.parseInt(i32, part[0..space], 10), .text = part[space + 1 ..] });
        }
        line.* = .{ .cells = found.items };
    }
    return lines;
}

fn expectDocument(document: documents.Document, account: ?[]const u8, declared: i64, names: []const []const u8) !void {
    if (account) |number| try equalText(number, &document.account.?) else try expect(document.account == null);
    try equal(declared, document.declared.cents);
    try equal(names.len, document.lines.len);
    for (names, document.lines) |name, line| try equalText(name, line.name);
}

test "reads the amounts as the banks write them" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const amount = @import("infrastructure/importing/bank/amount.zig");
    for ([_][]const u8{ "1.234,56", "R$ 1.234,56 C", "1.234,56*" }) |text| try equal(@as(i64, 123456), (try amount.of(a, text)).?.cents);
    for ([_][]const u8{ "-1.234,56", "1.234,56-", "1.234,56\u{a0}D", "- R$ 1.234,56" }) |text| {
        try equal(@as(i64, -123456), (try amount.of(a, text)).?.cents);
    }
    for ([_][]const u8{ "1234,56", "1,5", "a,00", "1.23,00", ".123,00", "1,0x", "", "12", "999.999.999.999.999,00" }) |text| {
        try equal(null, try amount.of(a, text));
    }
}

test "reads days and spaces" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const texts = @import("infrastructure/importing/bank/texts.zig");
    try equalText("a b c", try texts.plain(a, " a\u{2009}\t b\u{3000}c\u{202f}"));
    try equalText("é…", try texts.plain(a, "é…"));
    try expect(texts.day("31/02/2026") == null and texts.day("1/2/2026") == null and texts.day("aa/02/2026") == null);
    try expect(texts.day("09/01/0001") == null and texts.day("31/12/1899") == null);
    try equal(@as(u16, 1900), texts.day("01/01/1900").?.year);
    const last: @import("domain/shared/date.zig").Date = .{ .year = 2027, .month = 1, .day = 10 };
    try equal(@as(u16, 2026), texts.dayOfYear("31/12", last).?.year);
    try equal(@as(u16, 2027), texts.dayOfYear("01/01", last).?.year);
    // The 29th of February is of the last leap year.
    try equal(@as(u16, 2024), texts.dayOfYear("29/02", .{ .year = 2026, .month = 3, .day = 10 }).?.year);
    try equal(@as(u16, 1896), texts.dayOfYear("29/02", .{ .year = 1904, .month = 1, .day = 10 }).?.year);
    try expect(texts.dayOfYear("31/02", last) == null and texts.dayOfYear("3112", last) == null);
    try expect(try texts.accountEnd(a, "12-3 x", "-") == null);
    try equalText("", try texts.column(a, null, .{ .from = 0 }));
}

const btg_top = [_][]const u8{
    "10 Extrato de conta corrente",
    "10 BTG Pactual",
    "10 Período do 01/10/2026 a 31/10/2026",
    "10 Conta: 00123456-7",
};

test "reads a statement of BTG, with the yield no line shows" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(btg_top ++ [_][]const u8{
        "10 Saldo atual R$ 1.015,00 em conta",
        "10 05/10/2026 09h10|170 Pix recebido|295 Fulano de Teste|500 R$ 100,00",
        "170 Compra no débito",
        "10 05/10/2026 10h00|295 Mercado Inventado|500 -R$ 30,00",
        "10 05/10/2026 23h59|295 Saldo Diário|500 R$ 1.070,00",
        "10 06/10/2026 08h00|170 Tarifa|500 -R$ 60,00",
        "10 06/10/2026 23h59|295 Saldo Diário|500 R$ 1.011,00",
        "10 07/10/2026 23h59|295 Saldo Diário|500 R$ 1.011,00",
        "10 07/10/2026 23h59|295 Sem valor",
    }));
    try expect(try btg.accepts(a, lines));
    const document = (try btg.parse(a, lines)).?;
    try expectDocument(document, "4567", 1500, &.{
        "Pix recebido Fulano de Teste",
        "Compra no débito Mercado Inventado",
        "Tarifa",
        btg.yield_name,
        btg.yield_name,
    });
    try equal(@as(i64, 100), document.lines[3].amount.cents);
    try equal(@as(i64, 400), document.lines[4].amount.cents);
}

test "has no total in a statement of BTG without the balance of a day" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &.{ "10 Período do 01/10/2026 a 31/10/2026", "10 Saldo final R$ 1,00", "10 99/10/2026 09h10|500 1,00" });
    try expectDocument((try btg.parse(a, lines)).?, null, 0, &.{});
    const plain = try page(a, &.{ "10 Período do 01/10/2026 a 31/10/2026", "10 05/10/2026 09h10|295 Saldo Diário|500 1,00", "10 Saldo final 1,00" });
    try equal(@as(i64, 0), (try btg.parse(a, plain)).?.declared.cents);
    const open = try page(a, &.{ "10 Período do 01/10/2026 a 31/10/2026", "10 05/10/2026 09h10|295 Saldo Diário|500 1,00" });
    try equal(@as(i64, 0), (try btg.parse(a, open)).?.declared.cents);
    const loose = try page(a, &.{ "10 Período do 01/10/2026 a 31/10/2026", "10 05/10/2026 09h10|170 Pix|500 1,00" });
    try expect(try btg.parse(a, loose) == null);
    for ([_][]const u8{ "10 nada", "10 Período do amanhã", "10 Período do 01/10/2026", "10 Período do 01/10/2026 a nunca" }) |top| {
        try expect(try btg.parse(a, try page(a, &.{top})) == null);
    }
}

const sicoob_top = [_][]const u8{
    "10 SICOOB",
    "10 EXTRATO CONTA CORRENTE",
    "10 PERÍODO: 01/10/2026 - 31/10/2026",
    "10 CONTA: 12.345-6",
    "10 HISTÓRICO DE MOVIMENTAÇÃO",
    "10 DATA|145 HISTÓRICO|400 VALOR",
};

test "reads a statement of Sicoob, with value and sign in lines of their own" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(sicoob_top ++ [_][]const u8{
        "400 C",
        "400 8,00",
        "10 antes de tudo",
        "10 30/09|145 SALDO ANTERIOR|400 1.000,00C",
        "10 01/10|145 SALDO BLOQ. ANTERIOR|400 9,00C",
        "10 02/10|145 PIX RECEBIDO|400 50,00",
        "400 C",
        "400 D",
        "145 Fulano de Teste",
        "145 DOC.: 123",
        "145 ***.123.456-**",
        "400 20,00",
        "10 03/10|145 DÉBITO",
        "400 D",
        "10 04/10|145 SEM VALOR",
        "400 7,00",
        "400 3,00",
        "10 05/10|145 AGUARDAVA",
        "10 05/10|145 NUNCA VEIO",
        "10 31/10|145 SALDO DO DIA|400 1.030,00C",
        "10 RESUMO",
        "10 06/10|145 FORA|400 1,00C",
    }));
    try expect(try sicoob.accepts(a, lines));
    const document = (try sicoob.parse(a, lines)).?;
    try expectDocument(document, "3456", 3000, &.{ "PIX RECEBIDO Fulano de Teste", "DÉBITO", "SEM VALOR", "AGUARDAVA" });
    try equal(@as(i64, 5000), document.lines[0].amount.cents);
    try equal(@as(i64, -2000), document.lines[1].amount.cents);
    try equal(@as(i64, 300), document.lines[3].amount.cents);
}

test "refuses a statement of Sicoob that lacks a piece" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    for ([_][]const u8{ "10 nada", "10 PERÍODO: hoje", "10 PERÍODO: 01/10/2026", "10 PERÍODO: 01/10/2026 - nunca" }) |top| {
        try expect(try sicoob.parse(a, try page(a, &.{top})) == null);
    }
    try expect(try sicoob.parse(a, try page(a, &sicoob_top)) == null);
    const only = try page(a, &.{ "10 PERÍODO: 01/10/2026 - 31/10/2026", "10 HISTÓRICO DE MOVIMENTAÇÃO", "10 30/09|145 SALDO ANTERIOR|400 1,00C" });
    try expectDocument((try sicoob.parse(a, only)).?, null, 0, &.{});
    const loose = try page(a, &(sicoob_top ++ [_][]const u8{ "10 30/09|145 SALDO ANTERIOR|400 1,00C", "10 01/10|145 PIX|400 2,00C" }));
    try expect(try sicoob.parse(a, loose) == null);
}

const santander_top = [_][]const u8{
    "10 EXTRATO DE CONTA",
    "10 Período: 01/11/2026 a 30/11/2026",
    "10 Conta: 01.234567.8",
    "10 Saldo inicial|200 Saldo final",
    "10 R$ 100,00|200 R$ 140,00",
    "10 DETALHE DOS MOVIMENTOS",
};

test "reads a statement of Santander, with descriptions of two lines" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &(santander_top ++ [_][]const u8{
        "10 05/11/2026|100 PIX RECEBIDO|400 50,00|490 150,00",
        "100 TRANSFERENCIA PARA",
        "10 06/11/2026|400 -10,00|490 140,00",
        "100 FULANO DE TESTE",
        "10 07/11/2026|100 SEM VALOR",
        "10 99/11/2026|100 DIA ERRADO|400 1,00",
        "50 fora da coluna",
        "100 a|300 b",
        "450 depois",
    }));
    try expect(try santander.accepts(a, lines));
    const document = (try santander.parse(a, lines)).?;
    try expectDocument(document, "5678", 4000, &.{ "PIX RECEBIDO", "TRANSFERENCIA PARA FULANO DE TESTE" });
}

test "refuses a statement of Santander that lacks a piece" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const period = "10 Período: 01/11/2026 a 30/11/2026";
    for ([_][]const []const u8{
        &.{"10 nada"},
        &.{"10 Período: hoje"},
        &.{"10 Período: 01/11/2026"},
        &.{"10 Período: 01/11/2026 a nunca"},
        &.{period},
        &.{ period, "10 Saldo inicial" },
        &.{ period, "10 Saldo inicial", "10 x|200 1,00" },
        &.{ period, "10 Saldo inicial", "10 1,00|200 x" },
    }) |case| try expect(try santander.parse(a, try page(a, case)) == null);
    const bare = try page(a, &.{ period, "10 Saldo inicial", "10 1,00|200 1,00" });
    try expectDocument((try santander.parse(a, bare)).?, null, 0, &.{});
}

test "reads the checking account of a consolidated statement" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const lines = try page(a, &.{
        "10 EXTRATO CONSOLIDADO INTELIGENTE",
        "10 março/abc",
        "10 outubro/2026",
        "10 1234 56.789012-3",
        "10 Antes|55 NAO CONTA|400 9,00",
        "10 Data|55 Descrição|300 Nº Documento",
        "65 SALDO EM 30/09|500 100,00",
        "55 SEM DIA|400 1,00",
        "10 02/10|55 PIX ENVIADO|400 10,00-",
        "65 Fulano de Teste",
        "65 a|400 b",
        "55 COM SALDO|500 20,00 110,00",
        "55 SEM VALOR|200 x|495 30,00",
        "55 VAZIO|400 ",
        "30 MARGEM|400 5,00",
        "200 OUTRA COLUNA",
        "10 03/10",
        "65 SALDO EM 31/10|500 110,00",
        "55 DEPOIS|400 1,00",
    });
    try expect(try consolidated.accepts(a, lines));
    const document = (try consolidated.parse(a, lines)).?;
    try expectDocument(document, "0123", 1000, &.{ "PIX ENVIADO Fulano de Teste", "COM SALDO" });
    try equal(@as(i64, -1000), document.lines[0].amount.cents);
    try equal(@as(i64, 2000), document.lines[1].amount.cents);
}

test "refuses a consolidated statement that lacks a piece" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const top = "10 outubro/2026";
    const titles = "300 Nº Documento";
    for ([_][]const []const u8{
        &.{"10 nada"},
        &.{"10 maio/0000"},
        &.{ top, titles },
        &.{ top, titles, "65 SALDO EM|500 1,00" },
        &.{ top, titles, "65 SALDO EM|500 x", "65 SALDO EM|500 y" },
    }) |case| try expect(try consolidated.parse(a, try page(a, case)) == null);
    const bare = try page(a, &.{ top, titles, "65 SALDO EM|500 1,00", "65 SALDO EM|500 1,00" });
    try expectDocument((try consolidated.parse(a, bare)).?, null, 0, &.{});
}

test "reads the CSV of Flash" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const flash = @import("infrastructure/importing/layout/flash.zig");
    const text = "\n" ++ flash.header ++ "\r\n" ++
        "18/10/2026,10:00,\"Padaria, a Inventada\",\"-R$ 10,00\",Cartão,\"R$ 40,00\"\r\n" ++
        "  \r\n" ++
        "20/10/2026,10:00,Estorno,\"R$ 5,00\",Cartão,\"R$ 45,00\"\r\n" ++
        "17/10/2026,09:00,Recarga,\"R$ 50,00\",Saldo,\"R$ 50,00\"\r\n";
    try expect(flash.accepts(text));
    try expect(!flash.accepts("outra,coisa"));
    const document = (try flash.parse(a, text)).?;
    try expectDocument(document, null, 4000, &.{ "Padaria, a Inventada", "Estorno", "Recarga" });
    try equal(@as(u8, 17), document.from.day);
    try equal(@as(u8, 20), document.to.day);
    for ([_][]const u8{
        "",
        "17/10/2026,09:00,Cinco,\"1,00\",Saldo",
        "ontem,09:00,x,\"1,00\",s,\"1,00\"",
        "17/10/2026,09:00,x,um,s,\"1,00\"",
        "17/10/2026,09:00,x,\"1,00\",s,um",
    }) |row| {
        const sent = try std.mem.concat(a, u8, &.{ flash.header, "\n", row });
        try expect(try flash.parse(a, sent) == null);
    }
}
