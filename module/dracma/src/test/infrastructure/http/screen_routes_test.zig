const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const Status = @import("commons/protocol/http/status.zig").Status;
const ids = @import("domain/shared/id.zig");
const refusals = @import("infrastructure/http/wire/access_wire.zig");
const wire = @import("infrastructure/http/wire/screen_wire.zig");
const fixture = @import("screens_fixture.zig");

fn token(api: *Api, user: [16]u8) ![]const u8 {
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try api.open.open(.of(user, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));
    return api.allocator().dupe(u8, &opened);
}

/// Casa with what the fixture writes, and Bruno's token.
fn seeded(api: *Api) ![]const u8 {
    try api.init();
    const bruno = try token(api, memory.bruno);
    try fixture.seed(api, bruno);
    return bruno;
}

fn status(expected: Status, response: anytype) !void {
    try equal(expected, (try response).status);
}

fn refusedWith(api: *Api, expected: Status, key: []const u8, response: anytype) !void {
    const answered = try response;
    try equal(expected, answered.status);
    try equalText(key, (try api.decoded(refusals.Refused, answered)).key);
}

/// `/api/v1/ledgers/{casa}` and `rest`.
fn casa(api: *Api, comptime rest: []const u8) ![]const u8 {
    return api.route("/ledgers/{s}" ++ rest, memory.casa);
}

fn statementOf(api: *Api, bruno: []const u8, comptime query: []const u8) !wire.Statement {
    const answered = try api.call(.get, try casa(api, "/statement?year=2026&month=12" ++ query), bruno, "");
    try equal(Status.ok, answered.status);
    return api.decoded(wire.Statement, answered);
}

fn text(api: *Api, id: ids.Id) ![]const u8 {
    var buffer: [36]u8 = undefined;
    return api.allocator().dupe(u8, ids.text(id, &buffer));
}

fn lineNamed(found: wire.Statement, name: []const u8) ?wire.Line {
    for (found.lines) |line| {
        if (std.mem.eql(u8, line.name, name)) return line;
    }
    return null;
}

test "Extrato: the accounts with a statement by group, the banks checked; the figures and lines of the month, ready" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();

    const found = try statementOf(&api, bruno, "");
    try equal(@as(usize, 4), found.accounts.len);
    for (found.accounts) |account| {
        try expect(!std.mem.eql(u8, account.name, "Banco Antigo"));
        try equal(std.mem.eql(u8, account.name, "Nubank"), account.checked);
        const card = std.mem.eql(u8, account.name, "Cartão BTG");
        const broker = std.mem.eql(u8, account.name, "XP Investimentos");
        try equal(@as(wire.Group, if (card) .credit else if (broker) .broker else .bank), account.group);
    }
    const figures = found.figures.?;
    try equal(@as(i64, 0), figures.opening);
    try equal(@as(i64, 800_000), figures.increases);
    try equal(@as(i64, -171_250), figures.decreases);
    try equal(@as(i64, 628_750), figures.closing);

    try equal(@as(usize, 4), found.lines.len);
    try equalText("Aluguel", found.lines[0].name);
    try equalText("Despesas › Moradia › Aluguel", found.lines[0].path);
    try equalText("Nubank", found.lines[0].accounts);
    try equal(@as(i64, -150_000), found.lines[0].value);
    try equal(fixture.day(2026, 12, 5), found.lines[0].day);
    try expect(!found.lines[0].planned);
    // By its description, as the drawer titles it, and not by the name the bank gave it.
    try expect(lineNamed(found, "PIX PADARIA") == null);
    const imported = lineNamed(found, "Café").?;
    try equalText("Despesas › Mercado", imported.path);
    try equal(@as(i64, -1250), imported.value);
    try equalText("Receitas › Salário", lineNamed(found, "Salário de dezembro").?.path);
}

test "Extrato: the accounts checked, what is counted and the search change what the server computes" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const nubank, const carteira, const btg = .{ try text(&api, fixture.nubank), try text(&api, fixture.carteira), try text(&api, fixture.btg) };

    const two = try api.allocator().dupe(u8, try std.fmt.allocPrint(api.allocator(), "&accounts={s},{s}", .{ nubank, carteira }));
    const path = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/statement?year=2026&month=12"), two });
    const both = try api.decoded(wire.Statement, try api.call(.get, path, bruno, ""));
    try equal(@as(usize, 5), both.lines.len);
    const transfer = lineNamed(both, "Saque").?;
    try equalText("Ativo › Carteira", transfer.path);
    try equalText("Nubank, Carteira", transfer.accounts);
    try equal(@as(i64, 0), transfer.value);
    try equal(@as(i64, 20_000), transfer.gross);
    try expect(lineNamed(both, "Feira do mês").?.planned);
    try equal(@as(i64, 628_750 + 20_000 - 35_040), both.figures.?.closing);

    const planned = try api.decoded(wire.Statement, try api.call(.get, try std.mem.concat(api.allocator(), u8, &.{ path, "&show=planned" }), bruno, ""));
    try equal(@as(usize, 1), planned.lines.len);
    try equal(@as(i64, -35_040), planned.figures.?.decreases);
    const realized = try api.decoded(wire.Statement, try api.call(.get, try std.mem.concat(api.allocator(), u8, &.{ path, "&show=realized" }), bruno, ""));
    try equal(@as(usize, 4), realized.lines.len);
    const anything = try api.decoded(wire.Statement, try api.call(.get, try std.mem.concat(api.allocator(), u8, &.{ path, "&show=tudo" }), bruno, ""));
    try equal(@as(usize, 5), anything.lines.len);
    try equal(@as(i64, 648_750), realized.figures.?.closing);

    const card_path = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/statement?year=2026&month=12&accounts="), btg });
    const card = try api.decoded(wire.Statement, try api.call(.get, card_path, bruno, ""));
    try equal(@as(u32, 2), card.lines[0].number);
    try equal(@as(u32, 10), card.lines[0].count);
    try equal(@as(i64, -30_000), card.lines[0].value);

    try equal(@as(usize, 1), (try statementOf(&api, bruno, "&search=padaria")).lines.len);
    try equal(@as(usize, 1), (try statementOf(&api, bruno, "&search=CAFE")).lines.len);
    try equal(@as(usize, 0), (try statementOf(&api, bruno, "&search=nada")).lines.len);

    const none = try statementOf(&api, bruno, "&accounts=");
    try expect(none.figures == null);
    try equal(@as(usize, 0), none.lines.len);
    for (none.accounts) |account| try expect(!account.checked);
}

test "Extrato: a month or accounts that are none are refused" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const invalid = "screen.month.invalid";
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement?year=x&month=1"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement?year=2026"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement?year=2026&month=x"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement?year=2026&month=13"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/statement?year=0&month=1"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, invalid, api.call(.get, try casa(&api, "/installments?month=1"), bruno, ""));
    const accounts = "screen.accounts.invalid";
    try refusedWith(&api, .unprocessable_content, accounts, api.call(.get, try casa(&api, "/statement?year=2026&month=1&accounts=x"), bruno, ""));
}

fn purchaseNamed(found: wire.Installments, name: []const u8) ?wire.Purchase {
    for (found.purchases) |purchase| {
        if (std.mem.eql(u8, purchase.name, name)) return purchase;
    }
    return null;
}

test "Parcelamentos: the totals of the month, by card, the months ahead and the purchases with the search" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const path = try casa(&api, "/installments?year=2026&month=12");
    const found = try api.decoded(wire.Installments, try api.call(.get, path, bruno, ""));
    try equal(@as(i64, 52_500), found.total);
    try equal(@as(i64, 240_000), found.remaining);
    try equal(@as(u32, 2), found.count);
    try equal(wire.Month{ .year = 2027, .month = 8 }, found.last.?);
    try equal(@as(usize, 1), found.cards.len);
    try equalText("Cartão BTG", found.cards[0].card);
    try equal(@as(i64, 52_500), found.cards[0].total);
    try equal(@as(u32, 2), found.cards[0].count);
    try equal(@as(u32, 1), found.cards[0].ending);
    try equal(fixture.day(2026, 12, 15), found.cards[0].due);
    try equal(@as(usize, 9), found.months.len);
    try equal(@as(u32, 2026), found.months[0].year);
    try equal(@as(u32, 12), found.months[0].month);
    try equal(@as(i64, 52_500), found.months[0].total);
    try equal(@as(u32, 2027), found.months[8].year);
    try equal(@as(u32, 8), found.months[8].month);
    for (found.months[1..]) |month| try equal(@as(i64, 30_000), month.total);
    try equal(@as(usize, 2), found.purchases.len);
    const notebook = purchaseNamed(found, "Notebook").?;
    try equalText("Cartão BTG", notebook.card);
    try equal(@as(u32, 2), notebook.number);
    try equal(@as(u32, 10), notebook.count);
    try equal(@as(u32, 2000), notebook.progress);
    try equal(@as(i64, 30_000), notebook.value);
    try equal(@as(i64, 300_000), notebook.total);
    try equal(@as(i64, 240_000), notebook.remaining);
    try equal(wire.Month{ .year = 2026, .month = 11 }, notebook.first.?);
    try equal(wire.Month{ .year = 2027, .month = 8 }, notebook.last.?);
    try equal(fixture.day(2026, 12, 10), notebook.due);
    const glasses = purchaseNamed(found, "Óculos").?;
    try equal(@as(u32, 10_000), glasses.progress);
    try equal(@as(i64, 0), glasses.remaining);
    try equal(@as(i64, 52_500), found.sums.?.value);
    try equal(@as(i64, 390_000), found.sums.?.total);

    const searched = try std.mem.concat(api.allocator(), u8, &.{ path, "&search=oculos" });
    const one = try api.decoded(wire.Installments, try api.call(.get, searched, bruno, ""));
    try equal(@as(usize, 1), one.purchases.len);
    try equal(@as(i64, 22_500), one.sums.?.value);
    try equal(@as(i64, 52_500), one.total);

    const before = try api.decoded(wire.Installments, try api.call(.get, try casa(&api, "/installments?year=2025&month=1"), bruno, ""));
    try equal(@as(u32, 0), before.count);
    try expect(before.last == null);
    try equal(@as(usize, 0), before.purchases.len);
}

test "the accounts to pick: all of them in the tree's order, the roots by their names, each under its groups" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const found = try api.decoded(wire.Choices, try api.call(.get, try casa(&api, "/accounts"), bruno, ""));
    try equal(@as(usize, 14), found.accounts.len);
    var roots: u32 = 0;
    for (found.accounts) |choice| {
        if (choice.depth == 0) roots += 1;
        try equal(choice.depth == 2, choice.pickable);
        if (std.mem.eql(u8, choice.name, "Aluguel")) try equal(@as(u32, 2), choice.depth);
    }
    try equal(@as(u32, 5), roots);
    try equalText("Ativo", found.accounts[0].name);
}

test "Lançar writes the transaction the ledger decides on; what is missing or refused is said; Excluir removes it" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const path = try casa(&api, "/transactions");
    const launch: wire.Launch = .{ .description = "Conta de luz", .cents = 21_990, .day = fixture.day(2026, 12, 10), .realized = true, .account = fixture.nubank, .category = fixture.aluguel };

    var missing = launch;
    missing.category = null;
    try refusedWith(&api, .unprocessable_content, "entry.sides.required", api.call(.post, path, bruno, try api.encoded(missing)));
    missing = launch;
    missing.account = null;
    try refusedWith(&api, .unprocessable_content, "entry.sides.required", api.call(.post, path, bruno, try api.encoded(missing)));
    var wrong = launch;
    wrong.day = 9_000_000;
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, path, bruno, try api.encoded(wrong)));
    wrong = launch;
    wrong.installments = 70_000;
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, path, bruno, try api.encoded(wrong)));
    wrong = launch;
    wrong.description = " ";
    try refusedWith(&api, .unprocessable_content, "transaction.description.required", api.call(.post, path, bruno, try api.encoded(wrong)));
    try status(.bad_request, api.call(.post, path, bruno, "\xff"));

    const written = try api.decoded(wire.Launched, try api.call(.post, path, bruno, try api.encoded(launch)));
    const shown = try statementOf(&api, bruno, "");
    try expect(ids.eql(written.transaction, lineNamed(shown, "Conta de luz").?.transaction));

    const removal = try api.route("/ledgers/{s}/transactions/", memory.casa);
    const gone = try std.mem.concat(api.allocator(), u8, &.{ removal, try text(&api, written.transaction) });
    try status(.ok, api.call(.delete, gone, bruno, ""));
    try expect(lineNamed(try statementOf(&api, bruno, ""), "Conta de luz") == null);
    try refusedWith(&api, .not_found, "transaction.not_found", api.call(.delete, gone, bruno, ""));
    try status(.not_found, api.call(.delete, try std.mem.concat(api.allocator(), u8, &.{ removal, "x" }), bruno, ""));
}

test "a reader sees the screens and cannot write; a change kept in between is a conflict; what the storage fails goes up" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const ana = try token(&api, memory.ana);
    const path = try casa(&api, "/transactions");
    const launch = try api.encoded(wire.Launch{ .description = "Luz", .cents = 100, .day = fixture.day(2026, 12, 10), .account = fixture.nubank, .category = fixture.aluguel });

    try status(.ok, api.call(.get, try casa(&api, "/accounts"), ana, ""));
    try status(.forbidden, api.call(.post, path, ana, launch));

    const guards = @import("infrastructure/http/server/guard.zig");
    const outsider: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = .of(memory.ana, .{ .login = "ana", .name = "Ana" }, 0), .token = "" };
    try status(.not_found, api.bypass(.get, try casa(&api, "/accounts"), &outsider, ""));
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/accounts"), null, ""));
    try status(.not_found, api.bypass(.get, guards.prefix ++ "/ledgers/x/accounts", &outsider, ""));
    const reader: guards.Ticket = .{ .actor = .{ .user = memory.ana, .ledger = memory.casa, .role = .reader }, .session = outsider.session, .token = "" };
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/statement?year=2026&month=12"), null, ""));
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/installments?year=2026&month=12"), null, ""));
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/chart"), null, ""));
    try status(.forbidden, api.bypass(.post, path, &reader, launch));

    api.memory.keep_fails = error.Conflict;
    try refusedWith(&api, .conflict, "ledger.changed", api.call(.post, path, bruno, launch));
    api.memory.keep_fails = error.NoDatabase;
    try status(.internal_server_error, api.call(.post, path, bruno, launch));
    api.memory.keep_fails = null;
    api.memory.commit_fails = error.ConnectionLost;
    try status(.service_unavailable, api.call(.post, path, bruno, launch));
    api.memory.commit_fails = null;
    api.memory.load_fails = error.NoDatabase;
    try status(.internal_server_error, api.call(.get, try casa(&api, "/accounts"), bruno, ""));
}

test "out of memory at any point of a screen or of Lançar, the request fails and nothing is kept" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const version = api.memory.version;
    const nubank = try text(&api, fixture.nubank);
    const launch = try api.encoded(wire.Launch{ .description = "Luz", .cents = 100, .day = fixture.day(2026, 12, 10), .installments = 2, .account = fixture.nubank, .category = fixture.aluguel });
    const paths = [_][]const u8{
        try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/statement?year=2026&month=12&search=a&accounts="), nubank }),
        try casa(&api, "/installments?year=2026&month=12&search=a"),
        try casa(&api, "/accounts"),
        try casa(&api, "/chart?search=a"),
        try casa(&api, "/budget?year=2027&search=a"),
    };
    const transactions = try casa(&api, "/transactions");
    for (paths ++ [_][]const u8{transactions}, 0..) |path, index| {
        const method: @import("commons/protocol/http/method.zig").Method = if (index < paths.len) .get else .post;
        for (0..1500) |fail| {
            var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
            defer arena.deinit();
            var failing: std.testing.FailingAllocator = .init(arena.allocator(), .{ .fail_index = fail });
            _ = api.callIn(failing.allocator(), method, path, bruno, if (method == .post) launch else "") catch {};
        }
    }
    try expect(api.memory.version >= version);
}

fn rowNamed(found: wire.Chart, name: []const u8) ?wire.ChartRow {
    for (found.rows) |row| {
        if (std.mem.eql(u8, row.name, name)) return row;
    }
    return null;
}

fn chartOf(api: *Api, bruno: []const u8, comptime query: []const u8) !wire.Chart {
    const answered = try api.call(.get, try casa(api, "/chart" ++ query), bruno, "");
    try equal(Status.ok, answered.status);
    return api.decoded(wire.Chart, answered);
}

fn bit(t: wire.AccountType) u32 {
    return @as(u32, 1) << @intCast(@intFromEnum(t));
}

test "Plano de contas: the tree, the balances of the accounts of money at the end of the day and their sums" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const path = try std.fmt.allocPrint(api.allocator(), "?day={d}", .{fixture.day(2026, 12, 20)});
    const answered = try api.call(.get, try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/chart"), path }), bruno, "");
    const found = try api.decoded(wire.Chart, answered);
    try equal(fixture.day(2026, 12, 20), found.day);
    try equal(@as(usize, 14), found.rows.len);
    try equalText("Ativo", found.rows[0].name);
    try expect(found.rows[0].root);
    try equal(bit(.bank) | bit(.cash) | bit(.credit) | bit(.broker) | bit(.asset), found.rows[0].holds);
    try equal(@as(i64, 628_750), rowNamed(found, "Nubank").?.balance.?);
    try equal(@as(i64, 20_000), rowNamed(found, "Carteira").?.balance.?);
    try equal(@as(i64, -150_000), rowNamed(found, "Cartão BTG").?.balance.?);
    try equal(@as(u32, 0), rowNamed(found, "Nubank").?.holds);
    try expect(rowNamed(found, "Banco Antigo").?.inactive);
    try expect(rowNamed(found, "Aluguel").?.balance == null);
    try equal(@as(u32, 2), rowNamed(found, "Aluguel").?.depth);
    try expect(!rowNamed(found, "Aluguel").?.room);
    try equal(@as(u32, 0), rowNamed(found, "Aluguel").?.holds);
    try expect(rowNamed(found, "Moradia").?.room);
    try equal(@as(u32, 1), rowNamed(found, "Moradia").?.color);
    try expect(rowNamed(found, "Moradia").?.groups);
    try equal(@as(u32, 0), rowNamed(found, "Mercado").?.color);
    try equal(bit(.expense), rowNamed(found, "Despesas").?.holds);
    try equal(wire.Side{ .total = 618_750, .count = 4, .inactive = 1 }, found.assets.?);
    try equal(wire.Side{ .total = -150_000, .count = 1 }, found.liabilities.?);
    try equal(@as(i64, 468_750), found.net);

    const searched = try chartOf(&api, bruno, "?search=alug");
    try equal(@as(usize, 3), searched.rows.len);
    try equalText("Despesas", searched.rows[0].name);
    try equalText("Aluguel", searched.rows[2].name);
    try equal(@as(usize, 14), (try chartOf(&api, bruno, "")).rows.len);
    try refusedWith(&api, .unprocessable_content, "screen.day.invalid", api.call(.get, try casa(&api, "/chart?day=x"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, "screen.day.invalid", api.call(.get, try casa(&api, "/chart?day=99999999"), bruno, ""));
}

test "Plano de contas: Nova conta, its changes, inactivating and deleting go through the rules of the ledger" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const accounts = try casa(&api, "/chart/accounts");
    const created = try api.decoded(wire.Done, try api.call(.post, accounts, bruno, try api.encoded(wire.AccountSpec{ .name = "Lazer", .type = .expense, .parent = fixture.expense })));
    try equalText("Lazer", rowNamed(try chartOf(&api, bruno, ""), "Lazer").?.name);
    try expect(ids.eql(created.id, rowNamed(try chartOf(&api, bruno, ""), "Lazer").?.id));

    const short = try api.call(.post, accounts, bruno, try api.encoded(wire.AccountSpec{ .name = "a", .type = .expense, .parent = fixture.expense }));
    try equal(Status.unprocessable_content, short.status);
    const refused = try api.decoded(refusals.Refused, short);
    try equalText("account.name.min_length", refused.key);
    try equalText("min", refused.params[0].name);
    try equalText("2", refused.params[0].value);
    try status(.bad_request, api.call(.post, accounts, bruno, "\xff"));

    const one = try std.mem.concat(api.allocator(), u8, &.{ accounts, "/", try text(&api, fixture.mercado) });
    try status(.ok, api.call(.put, one, bruno, try api.encoded(wire.AccountSpec{ .name = "Supermercado", .type = .expense, .parent = fixture.expense })));
    try expect(rowNamed(try chartOf(&api, bruno, ""), "Supermercado") != null);
    try status(.bad_request, api.call(.put, one, bruno, "\xff"));
    const inactive = try std.mem.concat(api.allocator(), u8, &.{ one, "/inactive" });
    try status(.ok, api.call(.put, inactive, bruno, try api.encoded(wire.Inactive{ .inactive = true })));
    try expect(rowNamed(try chartOf(&api, bruno, ""), "Supermercado").?.inactive);
    try status(.bad_request, api.call(.put, inactive, bruno, "\xff"));

    try refusedWith(&api, .unprocessable_content, "account.rebase.required", api.call(.delete, one, bruno, ""));
    try refusedWith(&api, .unprocessable_content, "screen.accounts.invalid", api.call(.delete, try std.mem.concat(api.allocator(), u8, &.{ one, "?rebase=x" }), bruno, ""));
    const moved = try std.mem.concat(api.allocator(), u8, &.{ one, "?rebase=", try text(&api, fixture.aluguel) });
    try status(.ok, api.call(.delete, moved, bruno, ""));
    try expect(rowNamed(try chartOf(&api, bruno, ""), "Supermercado") == null);

    const nowhere = try std.mem.concat(api.allocator(), u8, &.{ accounts, "/x" });
    try status(.not_found, api.call(.put, nowhere, bruno, try api.encoded(wire.AccountSpec{ .name = "Lazer" })));
    try status(.not_found, api.call(.put, try std.mem.concat(api.allocator(), u8, &.{ nowhere, "/inactive" }), bruno, try api.encoded(wire.Inactive{})));
    try status(.not_found, api.call(.delete, nowhere, bruno, ""));
}

test "Projetos: the open projects by group with how far they went, the archived ones, and one of them whole" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const list = try api.decoded(wire.Projects, try api.call(.get, try casa(&api, "/projects"), bruno, ""));
    try equal(@as(usize, 2), list.groups.len);
    try equalText("Casa", list.groups[0].name);
    try equalText("Reforma da cozinha", list.groups[0].projects[0].name);
    try equal(@as(u32, 500), list.groups[0].projects[0].progress);
    try equalText("Sem grupo", list.groups[1].name);
    try expect(list.groups[1].id == null);
    try equalText("Viagem", list.groups[1].projects[0].name);
    try equal(@as(usize, 1), list.archived.len);
    try std.testing.expectEqualDeep(wire.ArchivedProject{ .id = fixture.mudanca, .name = "Mudança", .group = "Casa", .on = fixture.day(2026, 11, 30) }, list.archived[0]);
    try equal(@as(usize, 1), list.choices.len);
    const searched = try api.decoded(wire.Projects, try api.call(.get, try casa(&api, "/projects?search=mudan"), bruno, ""));
    try equal(@as(usize, 0), searched.groups.len);
    try equal(@as(usize, 1), searched.archived.len);

    const path = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/projects/"), try text(&api, fixture.cozinha) });
    const one = try api.decoded(wire.Project, try api.call(.get, path, bruno, ""));
    try equalText("Reforma da cozinha", one.name);
    try equalText("Casa", one.group_name);
    try expect(one.archived == null);
    try equal(@as(i64, 600_000), one.expected);
    try equal(@as(i64, 30_000), one.used);
    try equal(@as(u32, 500), one.progress);
    try equal(@as(u32, 1), one.touched);
    try equal(@as(u32, 1), one.transactions);
    try equal(@as(i64, 570_000), one.balance);
    try equal(@as(usize, 2), one.spends.len);
    try std.testing.expectEqualDeep(wire.Spend{ .name = "Moradia", .color = 1, .expected = 500_000, .balance = 500_000 }, one.spends[1]);
    try std.testing.expectEqualDeep(wire.Spend{ .name = "Mercado", .expected = 100_000, .used = 30_000, .progress = 3000, .balance = 70_000 }, one.spends[0]);
    try equal(@as(usize, 2), one.items.len);
    try equalText("Armário", one.items[0].description);
    try equalText("Moradia · Aluguel", one.items[0].category);
    try equal(@as(u32, 1), one.items[0].color);
    try std.testing.expectEqualDeep(wire.ProjectItem{ .id = fixture.pintura, .description = "Pintura", .category = "Mercado", .expected = 100_000, .used = 30_000, .entries = 1, .account = fixture.mercado }, one.items[1]);

    const trip = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/projects/"), try text(&api, fixture.viagem) });
    const empty = try api.decoded(wire.Project, try api.call(.get, trip, bruno, ""));
    try equalText("Sem grupo", empty.group_name);
    try equal(@as(u32, 0), empty.progress);
    const moved = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/projects/"), try text(&api, fixture.mudanca) });
    try equal(fixture.day(2026, 11, 30), (try api.decoded(wire.Project, try api.call(.get, moved, bruno, ""))).archived.?);
    const nowhere = try std.mem.concat(api.allocator(), u8, &.{ try casa(&api, "/projects/"), try text(&api, @splat(99)) });
    try refusedWith(&api, .not_found, "project.not_found", api.call(.get, nowhere, bruno, ""));
    try status(.not_found, api.call(.get, try casa(&api, "/projects/x"), bruno, ""));
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/projects"), null, ""));
    try status(.unauthorized, api.bypass(.get, path, null, ""));
}

test "Projetos: Novo grupo, Novo projeto, its name and group, Novo item, Arquivar and Reabrir" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const groups = try casa(&api, "/project-groups");
    const group = try api.decoded(wire.Done, try api.call(.post, groups, bruno, try api.encoded(wire.GroupSpec{ .name = "Lazer" })));
    try refusedWith(&api, .unprocessable_content, "project.group.name.required", api.call(.post, groups, bruno, try api.encoded(wire.GroupSpec{})));
    try status(.bad_request, api.call(.post, groups, bruno, "\xff"));

    const projects = try casa(&api, "/projects");
    const created = try api.decoded(wire.Done, try api.call(.post, projects, bruno, try api.encoded(wire.ProjectSpec{ .name = "Praia", .group = group.id })));
    try refusedWith(&api, .not_found, "project.group.not_found", api.call(.post, projects, bruno, try api.encoded(wire.ProjectSpec{ .name = "Serra", .group = @splat(77) })));
    try status(.bad_request, api.call(.post, projects, bruno, "\xff"));
    const one = try std.mem.concat(api.allocator(), u8, &.{ projects, "/", try text(&api, created.id) });
    try status(.ok, api.call(.put, one, bruno, try api.encoded(wire.ProjectSpec{ .name = "Praia de verão", .group = group.id })));
    try equalText("Praia de verão", (try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).name);
    try status(.bad_request, api.call(.put, one, bruno, "\xff"));
    try status(.not_found, api.call(.put, try std.mem.concat(api.allocator(), u8, &.{ projects, "/x" }), bruno, try api.encoded(wire.ProjectSpec{})));

    const items = try std.mem.concat(api.allocator(), u8, &.{ one, "/items" });
    try status(.ok, api.call(.post, items, bruno, try api.encoded(wire.ItemSpec{ .description = "Hotel", .account = fixture.mercado, .expected = 200_000 })));
    try equal(@as(i64, 200_000), (try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).expected);
    try refusedWith(&api, .unprocessable_content, "project.item.account.invalid", api.call(.post, items, bruno, try api.encoded(wire.ItemSpec{ .description = "Hotel", .expected = 1 })));
    try status(.bad_request, api.call(.post, items, bruno, "\xff"));
    try status(.not_found, api.call(.post, try std.mem.concat(api.allocator(), u8, &.{ projects, "/x/items" }), bruno, try api.encoded(wire.ItemSpec{})));

    const hotel = (try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).items[0];
    const item = try std.mem.concat(api.allocator(), u8, &.{ items, "/", try text(&api, hotel.id) });
    try status(.ok, api.call(.put, item, bruno, try api.encoded(wire.ItemSpec{ .description = "Pousada", .account = fixture.mercado, .expected = 250_000 })));
    const changed = (try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).items;
    try equal(@as(usize, 1), changed.len);
    try equalText("Pousada", changed[0].description);
    try equal(@as(i64, 250_000), changed[0].expected);
    try refusedWith(&api, .unprocessable_content, "project.item.account.invalid", api.call(.put, item, bruno, try api.encoded(wire.ItemSpec{ .description = "Pousada", .expected = 1 })));
    try status(.bad_request, api.call(.put, item, bruno, "\xff"));
    try status(.not_found, api.call(.put, try std.mem.concat(api.allocator(), u8, &.{ items, "/x" }), bruno, try api.encoded(wire.ItemSpec{})));
    try status(.not_found, api.call(.put, try std.mem.concat(api.allocator(), u8, &.{ projects, "/x/items/x" }), bruno, try api.encoded(wire.ItemSpec{})));

    const archive = try std.mem.concat(api.allocator(), u8, &.{ one, "/archived" });
    try status(.ok, api.call(.put, archive, bruno, try api.encoded(wire.Archive{ .archived = true, .day = fixture.day(2026, 12, 20) })));
    try equal(fixture.day(2026, 12, 20), (try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).archived.?);
    try status(.ok, api.call(.put, archive, bruno, try api.encoded(wire.Archive{})));
    try expect((try api.decoded(wire.Project, try api.call(.get, one, bruno, ""))).archived == null);
    try refusedWith(&api, .unprocessable_content, "screen.day.invalid", api.call(.put, archive, bruno, try api.encoded(wire.Archive{ .archived = true, .day = 9_000_000 })));
    try status(.bad_request, api.call(.put, archive, bruno, "\xff"));
    try status(.not_found, api.call(.put, try std.mem.concat(api.allocator(), u8, &.{ projects, "/x/archived" }), bruno, try api.encoded(wire.Archive{})));

    const trip = try std.mem.concat(api.allocator(), u8, &.{ projects, "/", try text(&api, fixture.viagem), "/archived" });
    try status(.ok, api.call(.put, trip, bruno, try api.encoded(wire.Archive{ .archived = true, .day = fixture.day(2026, 12, 20) })));
    const list = try api.decoded(wire.Projects, try api.call(.get, projects, bruno, ""));
    try equal(@as(usize, 2), list.groups.len);
    try equalText("Lazer", list.groups[1].name);
    try equalText("Praia de verão", list.groups[1].projects[0].name);
    try equalText("Sem grupo", list.archived[1].group);
}

fn budgetOf(api: *Api, bruno: []const u8, comptime query: []const u8) !wire.Budget {
    const answered = try api.call(.get, try casa(api, "/budget" ++ query), bruno, "");
    try equal(Status.ok, answered.status);
    return api.decoded(wire.Budget, answered);
}

fn budgetRow(found: wire.Budget, name: []const u8) ?wire.BudgetRow {
    for (found.rows) |row| {
        if (std.mem.eql(u8, row.name, name)) return row;
    }
    return null;
}

fn cell(api: *Api, account: ids.Id, month: u32, amount: i64, following: bool) ![]const u8 {
    return api.encoded(wire.BudgetCell{ .account = account, .month = month, .amount = amount, .following = following });
}

test "Orçamento: the realized of the year before copied, the rows, the result and the cards, ready" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const empty = try budgetOf(&api, bruno, "?year=2027");
    try equal(@as(u32, 2027), empty.year);
    try equal(@as(i64, 0), empty.income);
    try equal(@as(i64, 0), empty.percent);
    try equal(@as(usize, 6), empty.rows.len);
    try equalText("Receitas", empty.rows[0].name);
    try equal(wire.BudgetKind.group, empty.rows[0].kind);
    try equal(wire.BudgetKind.leaf, empty.rows[1].kind);
    try equal(wire.BudgetKind.title, empty.rows[2].kind);
    try equal(@as(u32, 1), budgetRow(empty, "Moradia").?.color);
    try equal(@as(u32, 2), budgetRow(empty, "Aluguel").?.depth);
    try equal(@as(i64, 800_000), budgetRow(empty, "Salário").?.before);

    try status(.ok, api.call(.post, try casa(&api, "/budget/2027/copy"), bruno, ""));
    const copied = try budgetOf(&api, bruno, "?year=2027");
    const salary = budgetRow(copied, "Salário").?;
    try equal(@as(i64, 800_000), salary.months[11]);
    try equal(@as(i64, 800_000), salary.total);
    try equal(@as(i64, 150_000), budgetRow(copied, "Aluguel").?.months[11]);
    try equal(@as(i64, 150_000), budgetRow(copied, "Moradia").?.months[11]);
    try equal(@as(i64, 800_000), copied.income);
    try equal(@as(i64, 66_667), copied.income_average);
    try equal(@as(i64, 331_250), copied.expense);
    try equal(@as(i64, 27_604), copied.expense_average);
    try equal(@as(i64, 468_750), copied.before);
    try equal(@as(i64, 5859), copied.percent);
    try equal(@as(i64, 83_750), budgetRow(copied, "Mercado").?.months[11]);
    try equal(copied.income - copied.expense, copied.total);
    try equal(copied.before, copied.total);
    try equal(@as(usize, 12), copied.result.len);
    try equal(@divFloor(copied.total * 20_000 + copied.income, copied.income * 2), copied.percent);

    const searched = try budgetOf(&api, bruno, "?year=2027&search=alug");
    try equal(@as(usize, 3), searched.rows.len);
    try equal(copied.total, searched.total);
}

test "Orçamento: a cell, the months after it, zero taking it out; what is refused is said; Limpar clears the year" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const cells = try casa(&api, "/budget/2027/cells");
    try status(.ok, api.call(.put, cells, bruno, try cell(&api, fixture.salario, 3, 900_000, true)));
    try status(.ok, api.call(.put, cells, bruno, try cell(&api, fixture.aluguel, 1, 160_000, false)));
    var found = try budgetOf(&api, bruno, "?year=2027");
    try equal(@as(i64, 0), budgetRow(found, "Salário").?.months[1]);
    try equal(@as(i64, 900_000), budgetRow(found, "Salário").?.months[2]);
    try equal(@as(i64, 9_000_000), found.income);
    try equal(@as(i64, 160_000), found.expense);
    try equal(@as(i64, -160_000), found.result[0]);
    try equal(@as(i64, 900_000), found.result[2]);
    try equal(@as(i64, 9822), found.percent);

    try status(.ok, api.call(.put, cells, bruno, try cell(&api, fixture.salario, 12, 0, false)));
    found = try budgetOf(&api, bruno, "?year=2027");
    try equal(@as(i64, 0), budgetRow(found, "Salário").?.months[11]);
    try equal(@as(i64, 900_000), budgetRow(found, "Salário").?.months[10]);

    try refusedWith(&api, .unprocessable_content, "budget.item.negative", api.call(.put, cells, bruno, try cell(&api, fixture.salario, 1, -1, false)));
    try refusedWith(&api, .unprocessable_content, "budget.month.range", api.call(.put, cells, bruno, try cell(&api, fixture.salario, 13, 1, false)));
    try refusedWith(&api, .unprocessable_content, "budget.month.range", api.call(.put, cells, bruno, try cell(&api, fixture.salario, 0, 1, false)));
    try refusedWith(&api, .unprocessable_content, "budget.month.range", api.call(.put, cells, bruno, try cell(&api, fixture.salario, 300, 1, false)));
    try refusedWith(&api, .unprocessable_content, "budget.item.account", api.call(.put, cells, bruno, try cell(&api, fixture.moradia, 1, 1, false)));
    try refusedWith(&api, .unprocessable_content, "screen.year.invalid", api.call(.put, try casa(&api, "/budget/1/cells"), bruno, try cell(&api, fixture.salario, 1, 1, false)));
    try status(.bad_request, api.call(.put, cells, bruno, "\xff"));
    try refusedWith(&api, .unprocessable_content, "screen.year.invalid", api.call(.get, try casa(&api, "/budget?year=x"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, "screen.year.invalid", api.call(.post, try casa(&api, "/budget/x/copy"), bruno, ""));
    try refusedWith(&api, .unprocessable_content, "screen.year.invalid", api.call(.delete, try casa(&api, "/budget/99999"), bruno, ""));
    const today = try budgetOf(&api, bruno, "");
    try expect(today.year >= 2026);

    try status(.ok, api.call(.delete, try casa(&api, "/budget/2027"), bruno, ""));
    try equal(@as(i64, 0), (try budgetOf(&api, bruno, "?year=2027")).income);

    const ana = try token(&api, memory.ana);
    try status(.ok, api.call(.get, try casa(&api, "/budget?year=2027"), ana, ""));
    try status(.forbidden, api.call(.put, cells, ana, try cell(&api, fixture.salario, 1, 1, false)));
    try status(.unauthorized, api.bypass(.get, try casa(&api, "/budget"), null, ""));
}
