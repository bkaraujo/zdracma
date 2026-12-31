const std = @import("std");
const equal = std.testing.expectEqual;
const strings = std.testing.expectEqualStrings;

const health = @import("application/admin.zig").health;
const samples = @import("samples.zig");

fn lineOf(report: health.Report, card: []const u8, label: []const u8) !health.Line {
    for (report.cards) |found| {
        if (!std.mem.eql(u8, found.title, card)) continue;
        for (found.lines) |line| if (std.mem.eql(u8, line.label, label)) return line;
    }
    return error.NotFound;
}

fn valueOf(report: health.Report, card: []const u8, label: []const u8) ![]const u8 {
    return (try lineOf(report, card, label)).value;
}

test "a server at ease: the cards of the prototype, values with 2 decimals, nothing to look at" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report = try health.report(arena.allocator(), samples.server);
    try strings("Saúde do servidor dracma que atende este livro.", report.source);
    try strings("10:42:15", report.updated);
    const titles = [_][]const u8{ "Processo", "Pool de conexões", "PostgreSQL", "Threads e conexões", "HTTP · últimos 5 min", "Sessões" };
    try equal(titles.len, report.cards.len);
    for (titles, report.cards) |title, card| try strings(title, card.title);
    try strings("2 d 4 h 12 min", try valueOf(report, "Processo", "No ar há"));
    try strings("182,40 MiB", try valueOf(report, "Processo", "Memória (RSS)"));
    try strings("Servidor", try valueOf(report, "Processo", "Modo"));
    try strings("3 de 10 (30,00%)", try valueOf(report, "Pool de conexões", "Em uso"));
    try strings("0", try valueOf(report, "Pool de conexões", "Esperas estouradas (30 s)"));
    try strings("0", try valueOf(report, "Pool de conexões", "Presas há mais de 60 s"));
    try strings("0,84 ms", try valueOf(report, "PostgreSQL", "Ida e volta (select 1)"));
    try strings("48,25 MiB", try valueOf(report, "PostgreSQL", "Tamanho do banco"));
    try strings("V006 · version", try valueOf(report, "PostgreSQL", "Última migração"));
    try strings("14 de 256 (5,47%)", try valueOf(report, "Threads e conexões", "Conexões abertas"));
    try strings("7,00 MiB", try valueOf(report, "Threads e conexões", "Pilha das fibras"));
    try strings("24,80", try valueOf(report, "HTTP · últimos 5 min", "Requisições por minuto"));
    try strings("97,58%", try valueOf(report, "HTTP · últimos 5 min", "2xx"));
    try strings("0,81%", try valueOf(report, "HTTP · últimos 5 min", "5xx"));
    try strings("20,00 ms", try valueOf(report, "HTTP · últimos 5 min", "Latência p95"));
    try strings("9", try valueOf(report, "Sessões", "Abertas"));
    for (report.cards) |card| {
        for (card.lines) |line| {
            const expected: health.Level = if (std.mem.eql(u8, line.label, "5xx")) .problem else .normal;
            try equal(expected, line.level);
        }
    }
    try equal(@as(usize, 5), report.minutes.len);
    try strings("118", report.minutes[0].total);
    try strings("117", report.minutes[0].ok);
    try strings("1", report.minutes[0].client);
    try strings("—", report.minutes[1].p50);
    try strings("Mais de 10.000,00 ms", report.minutes[2].p99);
    try strings("1.000,00 ms", report.minutes[2].p95);
    try equal(health.Level.problem, report.minutes[2].level);
    try strings("Erro", report.notices[0].level.name());
    try strings("Aviso", report.notices[1].level.name());
}

test "a server with its pool full: what to look at and what is wrong" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const report = try health.report(arena.allocator(), samples.full);
    try equal(health.Level.attention, (try lineOf(report, "Pool de conexões", "Em uso")).level);
    try equal(health.Level.attention, (try lineOf(report, "Pool de conexões", "Esperando conexão")).level);
    try equal(health.Level.problem, (try lineOf(report, "Pool de conexões", "Esperas estouradas (30 s)")).level);
    try equal(health.Level.attention, (try lineOf(report, "Pool de conexões", "Presas há mais de 60 s")).level);
    const trip = try lineOf(report, "PostgreSQL", "Ida e volta (select 1)");
    try strings("Não medido: pool cheio", trip.value);
    try equal(health.Level.attention, trip.level);
    try strings("—", try valueOf(report, "PostgreSQL", "Versão"));
    try strings("—", try valueOf(report, "PostgreSQL", "Tamanho do banco"));
    try strings("Não medida", try valueOf(report, "Processo", "Memória (RSS)"));
    try strings("3 h 5 min", try valueOf(report, "Processo", "No ar há"));
    try equal(health.Level.attention, (try lineOf(report, "Threads e conexões", "Fila de tarefas")).level);
    try equal(health.Level.attention, (try lineOf(report, "Threads e conexões", "Conexões abertas")).level);
    try equal(health.Level.attention, (try lineOf(report, "HTTP · últimos 5 min", "Latência p50")).level);
    const p95 = try lineOf(report, "HTTP · últimos 5 min", "Latência p95");
    try strings("Mais de 10.000,00 ms", p95.value);
    try equal(health.Level.attention, p95.level);
    try equal(@as(usize, 0), report.notices.len);
}

test "the standalone mode: the connection and the claim in place of the pool and the HTTP" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    const report = try health.report(scratch, samples.standalone);
    try strings("Saúde deste computador: modo standalone, sem servidor HTTP.", report.source);
    try equal(@as(usize, 3), report.cards.len);
    try strings("Conexão e trava", report.cards[1].title);
    try strings("Aberta, papel 52998224725", try valueOf(report, "Conexão e trava", "Conexão da sessão"));
    try strings("Exclusiva", try valueOf(report, "Conexão e trava", "Trava do banco"));
    try strings("menos de 1 min", try valueOf(report, "Processo", "No ar há"));
    try equal(@as(usize, 0), report.minutes.len);

    var closed = samples.standalone;
    closed.link = .{ .open = false, .login = "", .exclusive = false };
    closed.uptime_ms = 5 * 60_000;
    closed.database = .{ .unmeasured = .closed };
    const lost = try health.report(scratch, closed);
    try equal(health.Level.problem, (try lineOf(lost, "Conexão e trava", "Conexão da sessão")).level);
    try strings("Não tomada", try valueOf(lost, "Conexão e trava", "Trava do banco"));
    try strings("Não medido: sem conexão", try valueOf(lost, "PostgreSQL", "Ida e volta (select 1)"));
    try strings("5 min", try valueOf(lost, "Processo", "No ar há"));
    closed.database = .{ .unmeasured = .failed };
    try strings("Não medido: o banco não respondeu", try valueOf(try health.report(scratch, closed), "PostgreSQL", "Ida e volta (select 1)"));
}

test "numbers as Portuguese writes them: thousands, 2 decimals, percentages of nothing" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const scratch = arena.allocator();
    try strings("1.234.567,89", try health.decimal(scratch, 123_456_789));
    try strings("-0,05", try health.decimal(scratch, -5));
    try strings("0,00%", try health.percent(scratch, 3, 0));
    try strings("49,50%", try health.percent(scratch, 99, 200));
    try strings("1,00 MiB", try health.mebibytes(scratch, 1 << 20));
    try strings("0,01 ms", try health.milliseconds(scratch, 5));
}
