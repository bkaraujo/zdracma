//! Início, Evolução and Patrimônio as the server computes them for the web client, over the ledger of the fixture.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const Status = @import("commons/protocol/http/status.zig").Status;
const ids = @import("domain/shared/id.zig");
const wire = @import("infrastructure/http/wire/report_wire.zig");
const fixture = @import("screens_fixture.zig");

/// Casa with what the fixture writes, and Bruno's token.
fn seeded(api: *Api) ![]const u8 {
    try api.init();

    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try api.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));
    const bruno = try api.allocator().dupe(u8, &opened);
    try fixture.seed(api, bruno);
    return bruno;
}

/// `/api/v1/ledgers/{casa}` and `rest` with `args`.
fn pathOf(api: *Api, comptime rest: []const u8, args: anytype) ![]const u8 {
    const guards = @import("infrastructure/http/server/guard.zig");
    return std.fmt.allocPrint(api.allocator(), guards.prefix ++ "/ledgers/{s}" ++ rest, .{try text(api, memory.casa)} ++ args);
}

fn read(api: *Api, comptime T: type, bruno: []const u8, comptime rest: []const u8, args: anytype) !T {
    const path = try pathOf(api, rest, args);
    const answered = try api.call(.get, path, bruno, "");
    try equal(Status.ok, answered.status);
    return api.decoded(T, answered);
}

fn refused(api: *Api, bruno: []const u8, comptime rest: []const u8, key: []const u8) !void {
    const answered = try api.call(.get, try pathOf(api, rest, .{}), bruno, "");
    try equal(Status.unprocessable_content, answered.status);

    const refusals = @import("infrastructure/http/wire/access_wire.zig");
    try equalText(key, (try api.decoded(refusals.Refused, answered)).key);
}

fn text(api: *Api, id: ids.Id) ![]const u8 {
    var buffer: [36]u8 = undefined;
    return api.allocator().dupe(u8, ids.text(id, &buffer));
}

fn rowNamed(found: wire.Evolution, name: []const u8) ?wire.EvolutionRow {
    for (found.rows) |row| {
        if (std.mem.eql(u8, row.name, name)) return row;
    }
    return null;
}

test "Início: what came into and went out of the accounts of money in the months up to that of the day" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const found = try read(&api, wire.Home, bruno, "/home?span=3&day={d}", .{fixture.day(2026, 12, 21)});
    try equal(@as(usize, 3), found.months.len);
    try std.testing.expectEqualDeep(wire.HomeMonth{ .year = 2026, .month = 10 }, found.months[0]);
    try std.testing.expectEqualDeep(wire.HomeMonth{ .year = 2026, .month = 12, .incoming = 800_000, .outgoing = 151_250 }, found.months[2]);
    try equal(@as(i64, 800_000), found.incoming);
    try equal(@as(i64, 151_250), found.outgoing);
    try equal(@as(i64, 648_750), found.net);
    try equal(@as(usize, 6), (try read(&api, wire.Home, bruno, "/home", .{})).months.len);
    try refused(&api, bruno, "/home?span=5", "screen.span.invalid");
    try refused(&api, bruno, "/home?span=x", "screen.span.invalid");
    try refused(&api, bruno, "/home?day=x", "screen.day.invalid");
}

test "Evolução: Receitas, each account under Despesas with its share of the income and its tint, and the result" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const found = try read(&api, wire.Evolution, bruno, "/evolution?year=2026", .{});
    try equal(@as(u32, 2026), found.year);
    try equal(@as(usize, 4), found.rows.len);
    const income = found.rows[0];
    try equalText("Receitas", income.name);
    try equal(wire.EvolutionKind.income, income.kind);
    try equal(@as(i64, 800_000), income.cells[11].value);
    try equal(@as(i64, 800_000), income.cells[12].value);
    try equal(@as(i64, 200_000), income.cells[13].value);
    try expect(income.cells[11].share == null);

    const market = rowNamed(found, "Mercado").?;
    try equal(wire.EvolutionKind.expense, market.kind);
    try equal(@as(u32, 0), market.color);
    try std.testing.expectEqualDeep(wire.EvolutionCell{ .value = 22_500, .heat = .low }, market.cells[8]);
    try std.testing.expectEqualDeep(wire.EvolutionCell{ .value = 52_500 }, market.cells[10]);
    try std.testing.expectEqualDeep(wire.EvolutionCell{ .value = 83_750, .share = 1047, .heat = .high }, market.cells[11]);
    try std.testing.expectEqualDeep(wire.EvolutionCell{}, market.cells[0]);
    try equal(@as(i64, 45_313), market.cells[13].value);
    const home = rowNamed(found, "Moradia").?;
    try equal(@as(u32, 1), home.color);
    try std.testing.expectEqualDeep(wire.EvolutionCell{ .value = 150_000, .share = 1875, .heat = .high }, home.cells[11]);

    const result = found.rows[3];
    try equalText("Resultado", result.name);
    try equal(wire.EvolutionKind.result, result.kind);
    try expect(result.id == null);
    try equal(@as(i64, -22_500), result.cells[8].value);
    try equal(@as(i64, 566_250), result.cells[11].value);
    try equal(@as(i64, 468_750), result.cells[12].value);
    try equal(@as(i64, 117_188), result.cells[13].value);

    const planned = try read(&api, wire.Evolution, bruno, "/evolution?year=2026&planned=true", .{});
    try equal(@as(i64, 118_790), rowNamed(planned, "Mercado").?.cells[11].value);
    const searched = try read(&api, wire.Evolution, bruno, "/evolution?year=2026&search=merc", .{});
    try equal(@as(usize, 2), searched.rows.len);
    try equal(@as(u32, 2025), (try read(&api, wire.Evolution, bruno, "/evolution?year=2025", .{})).year);
    try expect((try read(&api, wire.Evolution, bruno, "/evolution", .{})).year >= 2026);
    try refused(&api, bruno, "/evolution?year=x", "screen.year.invalid");
}

test "Evolução: what a value is made of, the path of its account and its transactions; the result has none" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const market = try text(&api, fixture.mercado);
    const month = try read(&api, wire.EvolutionDetail, bruno, "/evolution/detail?year=2026&column=11&account={s}", .{market});
    try equalText("Despesas › Mercado", month.title);
    try equal(@as(i64, 83_750), month.value);
    try equal(@as(usize, 4), month.entries.len);
    var installment = false;
    for (month.entries) |entry| installment = installment or std.mem.eql(u8, entry.description, "Notebook (2/10)");
    try expect(installment);
    const year = try read(&api, wire.EvolutionDetail, bruno, "/evolution/detail?year=2026&column=12&account={s}&planned=true", .{market});
    try equal(@as(usize, 5), year.entries.len);
    const income = try read(&api, wire.EvolutionDetail, bruno, "/evolution/detail?year=2026&column=13&account={s}", .{try text(&api, fixture.income)});
    try equalText("Receitas", income.title);
    try equal(@as(i64, 200_000), income.value);
    const result = try read(&api, wire.EvolutionDetail, bruno, "/evolution/detail?year=2026&column=12", .{});
    try equalText("Resultado", result.title);
    try equal(@as(i64, 468_750), result.value);
    try equal(@as(usize, 0), result.entries.len);
    const unknown = try read(&api, wire.EvolutionDetail, bruno, "/evolution/detail?year=2026&column=8&account={s}", .{try text(&api, @splat(99))});
    try equalText("Resultado", unknown.title);
    try equal(@as(i64, -22_500), unknown.value);
}

test "Evolução: a column, an account or a year that is none is refused" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    try refused(&api, bruno, "/evolution/detail?year=2026&column=14", "screen.column.invalid");
    try refused(&api, bruno, "/evolution/detail?year=2026", "screen.column.invalid");
    try refused(&api, bruno, "/evolution/detail?year=2026&column=1&account=x", "screen.accounts.invalid");
    try refused(&api, bruno, "/evolution/detail?year=x&column=1", "screen.year.invalid");
    try refused(&api, bruno, "/net-worth/memory?year=2026&column=13", "screen.column.invalid");
    try refused(&api, bruno, "/net-worth/memory?year=2026&column=1&account=x", "screen.accounts.invalid");
    try refused(&api, bruno, "/net-worth/memory?year=x&column=1", "screen.year.invalid");
    try refused(&api, bruno, "/net-worth?year=x", "screen.year.invalid");
    try refused(&api, bruno, "/evolution/detail?year=2026&column=x", "screen.column.invalid");
}

test "Início, Evolução and Patrimônio need a session" {
    var api: Api = undefined;
    _ = try seeded(&api);
    defer api.deinit();
    const paths = [_][]const u8{ "/home", "/evolution", "/evolution/detail?column=1", "/net-worth", "/net-worth/memory?column=1" };
    inline for (paths) |rest| try equal(Status.unauthorized, (try api.bypass(.get, try pathOf(&api, rest, .{}), null, "")).status);
}

fn worthRow(found: wire.NetWorth, name: []const u8) ?wire.WorthRow {
    for (found.rows) |row| {
        if (std.mem.eql(u8, row.name, name)) return row;
    }
    return null;
}

test "Patrimônio: the balances of each month as they add to the net worth, the figures and what the assets are made of" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const found = try read(&api, wire.NetWorth, bruno, "/net-worth?year=2026", .{});
    try equal(@as(u32, 11), found.last);
    try equal(@as(i64, 618_750), found.assets);
    try equal(@as(i64, 618_750), found.assets_change);
    try equal(@as(i64, -150_000), found.liabilities);
    try equal(@as(i64, 468_750), found.worth[11]);
    try equal(@as(i64, -97_500), found.worth[10]);
    try equal(@as(i64, 566_250), found.month_change);
    try equal(@as(i64, 468_750), found.grown);
    try expect(found.growth == null);
    const nubank = worthRow(found, "Nubank").?;
    try equal(wire.WorthKind.account, nubank.kind);
    try equal(@as(u32, 1), nubank.depth);
    try equal(@as(i64, 628_750), nubank.balances[11]);
    try equal(@as(i64, 628_750), nubank.variation);
    const card = worthRow(found, "Cartão BTG").?;
    try equal(@as(i64, -150_000), card.balances[11]);
    try equal(@as(u32, 0), card.color);
    try equal(wire.WorthKind.group, worthRow(found, "Ativo").?.kind);
    const total = found.rows[found.rows.len - 1];
    try equal(wire.WorthKind.total, total.kind);
    try expect(total.id == null);
    try equal(@as(i64, 468_750), total.variation);
    try equal(@as(usize, 4), found.parts.len);
    var shares: i64 = 0;
    for (found.parts) |part| shares += @intFromBool(part.color > 0);
    try equal(@as(i64, 4), shares);
    const searched = try read(&api, wire.NetWorth, bruno, "/net-worth?year=2026&search=nub", .{});
    try equal(@as(usize, 3), searched.rows.len);
    try expect((try read(&api, wire.NetWorth, bruno, "/net-worth", .{})).year >= 2026);
    const before = try read(&api, wire.NetWorth, bruno, "/net-worth?year=2025", .{});
    try equal(@as(i64, 0), before.parts[0].share);
    const next = try read(&api, wire.NetWorth, bruno, "/net-worth?year=2027", .{});
    try equal(@as(i64, 468_750), next.previous);
    try expect(next.growth != null);
}

test "Patrimônio: the memória de cálculo of a month, of the change in the year and of the net worth" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const nubank = try text(&api, fixture.nubank);
    const month = try read(&api, wire.Memory, bruno, "/net-worth/memory?year=2026&column=11&account={s}", .{nubank});
    try equalText("Nubank · dez/26", month.title);
    try equal(@as(usize, 4), month.lines.len);
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "+ Acréscimos", .value = 800_000 }, month.lines[1]);
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "= Saldo final", .value = 628_750, .strong = true }, month.lines[3]);
    try equal(@as(usize, 4), month.entries.len);
    const card = try read(&api, wire.Memory, bruno, "/net-worth/memory?year=2026&column=11&account={s}", .{try text(&api, fixture.btg)});
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "Saldo anterior", .value = -97_500 }, card.lines[0]);
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "− Reduções", .value = 52_500 }, card.lines[2]);
    const change = try read(&api, wire.Memory, bruno, "/net-worth/memory?year=2026&column=12&account={s}", .{nubank});
    try equalText("Nubank · Variação de 2026", change.title);
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "= Variação", .value = 628_750, .strong = true }, change.lines[2]);
    const worth = try read(&api, wire.Memory, bruno, "/net-worth/memory?year=2026&column=11", .{});
    try equalText("Patrimônio líquido · dez/26", worth.title);
    try std.testing.expectEqualDeep(wire.MemoryLine{ .label = "= Patrimônio líquido", .value = 468_750, .strong = true }, worth.lines[2]);
    try equal(@as(usize, 0), worth.entries.len);
    const whole = try read(&api, wire.Memory, bruno, "/net-worth/memory?year=2026&column=12&account={s}", .{try text(&api, @splat(99))});
    try equal(@as(i64, 468_750), whole.lines[2].value);
}

test "Evolução and Patrimônio follow the day of the browser, not the server's" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const autumn = fixture.day(2026, 10, 31);
    const market = try text(&api, fixture.mercado);
    // Two months more by November 1st: what the average counts.
    const by_october = try read(&api, wire.Evolution, bruno, "/evolution?year=2026&day={d}", .{autumn});
    const by_november = try read(&api, wire.Evolution, bruno, "/evolution?year=2026&day={d}", .{autumn + 1});
    try expect(rowNamed(by_october, "Mercado").?.cells[13].value != rowNamed(by_november, "Mercado").?.cells[13].value);
    const detail = "/evolution/detail?year=2026&column=13&account={s}&day={d}";
    const average = try read(&api, wire.EvolutionDetail, bruno, detail, .{ market, autumn });
    try equal(rowNamed(by_october, "Mercado").?.cells[13].value, average.value);
    try equal(@as(u32, 9), (try read(&api, wire.NetWorth, bruno, "/net-worth?year=2026&day={d}", .{autumn})).last);
    try equal(@as(u32, 10), (try read(&api, wire.NetWorth, bruno, "/net-worth?year=2026&day={d}", .{autumn + 1})).last);
    // The turn of the year is the browser's too.
    try equal(@as(u32, 2031), (try read(&api, wire.NetWorth, bruno, "/net-worth?day={d}", .{fixture.day(2031, 1, 1)})).year);
    const paths = [_][]const u8{ "/evolution?", "/evolution/detail?column=1&", "/net-worth?", "/net-worth/memory?column=1&", "/budget?" };
    inline for (paths) |path| try refused(&api, bruno, path ++ "day=x", "screen.day.invalid");
}
