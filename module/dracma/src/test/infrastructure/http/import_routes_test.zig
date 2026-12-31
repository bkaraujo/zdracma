//! Importação and Conflitos as the server computes them for the web client: the CSV of Flash read, reviewed against an
//! account with the choices made, and written; the queue of conflicts.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const http = @import("commons/protocol/http.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const refusals = @import("infrastructure/http/wire/access_wire.zig");
const wire = @import("infrastructure/http/wire/import_wire.zig");
const fixture = @import("screens_fixture.zig");

const flash = "module/dracma/src/test/fixtures/flash-statement-2026-10.csv";

fn seeded(api: *Api) ![]const u8 {
    try api.init();
    const opened = try api.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));
    const bruno = try api.allocator().dupe(u8, &opened);
    try fixture.seed(api, bruno);
    return bruno;
}

fn bytesOf(api: *Api) ![]const u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, flash, api.allocator(), .limited(1 << 20));
}

fn post(api: *Api, bruno: []const u8, comptime rest: []const u8, file: wire.ImportFile) !http.Response {
    return api.call(.post, try api.route("/ledgers/{s}" ++ rest, memory.casa), bruno, try api.encoded(file));
}

fn review(api: *Api, bruno: []const u8, file: wire.ImportFile) !wire.ImportReview {
    const answered = try post(api, bruno, "/import/review", file);
    try equal(http.Status.ok, answered.status);
    return api.decoded(wire.ImportReview, answered);
}

fn refused(api: *Api, expected: http.Status, key: []const u8, response: anytype) !refusals.Refused {
    const answered = try response;
    try equal(expected, answered.status);
    const found = try api.decoded(refusals.Refused, answered);
    try equalText(key, found.key);
    return found;
}

/// Only line `index` chosen, into `category` (none keeps the suggestion).
fn only(index: u32, category: ?[16]u8) []const wire.ImportChoice {
    const all = std.heap.page_allocator.alloc(wire.ImportChoice, 14) catch return &.{};
    for (all, 0..) |*choice, at| choice.* = .{ .index = @intCast(at), .include = at == index, .category = if (at == index) category else null };
    return all;
}

test "Importação: the file read against the likely account, every new line chosen, the warning while one has no category" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const bytes = try bytesOf(&api);
    const found = try review(&api, bruno, .{ .bytes = bytes });
    try equal(wire.Issuer.flash, found.issuer);
    try equal(wire.DocumentKind.statement, found.kind);
    try expect(found.matches);
    try equal(found.declared, found.total);
    try equal(@as(usize, 14), found.lines.len);
    try equal(@as(u32, 14), found.count);
    try equal(@as(u32, 14), found.missing);
    try equal(@as(u32, 0), found.duplicates);
    try equal(found.total, found.chosen_total);
    try equalText("14 linhas marcadas sem categoria: escolha a categoria para importar.", found.warning);
    try expect(found.accounts.len >= 3);
    try equalText("Farmácia Modelo", found.lines[0].name);
    try equal(wire.LineStatus.new, found.lines[0].status);

    const one = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank, .choices = only(0, fixture.mercado) });
    try equal(fixture.nubank, one.account);
    try equal(@as(u32, 1), one.count);
    try equal(@as(i64, -11_186), one.chosen_total);
    try equalText("", one.warning);
    try equalText("Despesas › Mercado", one.lines[0].category_name);
    try equal(wire.Source.chosen, one.lines[0].source);
    try expect(!one.lines[1].include);
    const bare = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank, .choices = only(0, null) });
    try equalText("1 linha marcada sem categoria: escolha a categoria para importar.", bare.warning);
    const none = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank, .choices = only(99, null) });
    try equalText("Marque ao menos uma linha para importar.", none.warning);
    const gone = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank, .choices = only(0, @splat(99)) });
    try expect(gone.lines[0].category == null);
}

test "Importação: Importar writes the lines chosen; then they are in the book, and a rule or the history suggests" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const bytes = try bytesOf(&api);

    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const rule = ledger_wire.Payload{ .change = .{ .rule_saved = .{ .id = @splat(61), .prefix = "POSTO", .category = fixture.mercado } } };
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);
    const kept = try api.call(.post, changes, bruno, try api.encoded(ledger_wire.Change{ .version = api.memory.version, .payloads = &.{rule} }));
    try equal(http.Status.ok, kept.status);

    const named = try api.allocator().dupe(wire.ImportChoice, only(0, fixture.mercado));
    named[0].description = "Remédios";
    const typed = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank, .choices = named });
    try equalText("Remédios", typed.lines[0].description);
    try equalText("", typed.lines[9].description);
    const done = try post(&api, bruno, "/import/confirm", .{ .bytes = bytes, .account = fixture.nubank, .choices = named });
    try equal(http.Status.ok, done.status);
    const after = try review(&api, bruno, .{ .bytes = bytes, .account = fixture.nubank });
    try equal(wire.LineStatus.duplicate, after.lines[0].status);
    try expect(!after.lines[0].include);
    try equal(@as(u32, 1), after.duplicates);
    try equal(wire.Source.history, after.lines[9].source);
    try equalText("Despesas › Mercado", after.lines[9].category_name);
    try equalText("Remédios", after.lines[9].description);
    try equal(wire.Source.rule, after.lines[6].source);

    _ = try refused(&api, .unprocessable_content, "import.lines.none", post(&api, bruno, "/import/confirm", .{ .bytes = bytes, .account = fixture.nubank, .choices = only(99, null) }));
    const line = try refused(&api, .unprocessable_content, "import.category.required", post(&api, bruno, "/import/confirm", .{ .bytes = bytes, .account = fixture.nubank, .choices = only(1, null) }));
    try equalText("line", line.params[0].name);
    try equalText("2", line.params[0].value);
}

test "Prefixos: created, listed with the search, changed and deleted; the review gives what they have" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    const ids = @import("domain/shared.zig").id;
    const path = try api.route("/ledgers/{s}/import/prefixes", memory.casa);
    const full: wire.ImportPrefixSpec = .{ .prefix = "posto", .description = "Combustível", .category = fixture.mercado, .note = "Carro" };
    const created = try api.call(.post, path, bruno, try api.encoded(full));
    try equal(http.Status.ok, created.status);
    const id = (try api.decoded(screen_wire.Done, created)).id;
    const noted = try api.call(.post, path, bruno, try api.encoded(wire.ImportPrefixSpec{ .prefix = "Farmácia", .note = "Saúde" }));
    try equal(http.Status.ok, noted.status);
    _ = try refused(&api, .unprocessable_content, "rule.empty", api.call(.post, path, bruno, try api.encoded(wire.ImportPrefixSpec{ .prefix = "Outra" })));

    const listed = (try api.decoded(wire.ImportPrefixes, try api.call(.get, path, bruno, ""))).prefixes;
    try equal(@as(usize, 2), listed.len);
    try equalText("FARMÁCIA", listed[0].prefix);
    try expect(listed[0].category == null);
    try equalText("", listed[0].category_name);
    try equalText("Combustível", listed[1].description);
    try equalText("Despesas › Mercado", listed[1].category_name);
    for ([_][]const u8{ "farmacia", "combustivel", "mercado", "saude", "nada" }, [_]usize{ 1, 1, 1, 1, 0 }) |text, count| {
        const searched = try std.fmt.allocPrint(api.allocator(), "{s}?search={s}", .{ path, text });
        try equal(count, (try api.decoded(wire.ImportPrefixes, try api.call(.get, searched, bruno, ""))).prefixes.len);
    }

    const found = try review(&api, bruno, .{ .bytes = try bytesOf(&api), .account = fixture.nubank });
    try equalText("Combustível", found.lines[6].description);
    try equalText("Carro", found.lines[6].note);
    try equalText("POSTO", found.lines[6].prefix);
    try equalText("Saúde", found.lines[0].note);
    try equal(wire.Source.none, found.lines[0].source);
    try equalText("", found.lines[1].note);

    var text: [36]u8 = undefined;
    const one = try std.fmt.allocPrint(api.allocator(), "{s}/{s}", .{ path, ids.text(id, &text) });
    try equal(http.Status.ok, (try api.call(.put, one, bruno, try api.encoded(wire.ImportPrefixSpec{ .prefix = "posto", .note = "Moto" }))).status);
    const changed = (try api.decoded(wire.ImportPrefixes, try api.call(.get, path, bruno, ""))).prefixes[1];
    try equalText("Moto", changed.note);
    try expect(changed.category == null);
    const described: wire.ImportPrefixSpec = .{ .prefix = "posto", .description = "Moto" };
    try equal(http.Status.ok, (try api.call(.put, one, bruno, try api.encoded(described))).status);
    try equalText("", (try api.decoded(wire.ImportPrefixes, try api.call(.get, path, bruno, ""))).prefixes[1].note);
    try equal(http.Status.ok, (try api.call(.delete, one, bruno, "")).status);
    _ = try refused(&api, .not_found, "rule.not_found", api.call(.delete, one, bruno, ""));
    _ = try refused(&api, .not_found, "rule.not_found", api.call(.put, one, bruno, try api.encoded(full)));

    const broken = try std.fmt.allocPrint(api.allocator(), "{s}/x", .{path});
    try equal(http.Status.not_found, (try api.call(.put, broken, bruno, try api.encoded(full))).status);
    try equal(http.Status.not_found, (try api.call(.delete, broken, bruno, "")).status);
    try equal(http.Status.bad_request, (try api.call(.put, one, bruno, "\xff")).status);
    try equal(http.Status.bad_request, (try api.call(.post, path, bruno, "\xff")).status);
    try equal(http.Status.unauthorized, (try api.bypass(.get, path, null, "")).status);
    const opened = try api.open.open(.of(memory.ana, .{ .login = "y", .name = "Y" }, sessions.nowMs(api.open.io)));
    const ana = try api.allocator().dupe(u8, &opened);
    try equal(http.Status.forbidden, (try api.call(.post, path, ana, try api.encoded(full))).status);
}

test "Importação: a file or an account that can't be is refused, and a reader can't import" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    _ = try refused(&api, .unprocessable_content, "import.file.required", post(&api, bruno, "/import/review", .{}));
    _ = try refused(&api, .unprocessable_content, "import.layout", post(&api, bruno, "/import/review", .{ .bytes = "a,b\n" }));
    _ = try refused(&api, .unprocessable_content, "import.unreadable", post(&api, bruno, "/import/review", .{ .bytes = "%PDF-1.4 x", .password = "x" }));
    const bytes = try bytesOf(&api);
    _ = try refused(&api, .unprocessable_content, "import.account.invalid", post(&api, bruno, "/import/review", .{ .bytes = bytes, .account = fixture.salario }));
    _ = try refused(&api, .unprocessable_content, "import.account.invalid", post(&api, bruno, "/import/confirm", .{ .bytes = bytes, .account = fixture.salario }));
    const path = try api.route("/ledgers/{s}/import/review", memory.casa);
    try equal(http.Status.bad_request, (try api.call(.post, path, bruno, "\xff")).status);
    try equal(http.Status.unauthorized, (try api.bypass(.post, path, null, try api.encoded(wire.ImportFile{ .bytes = bytes }))).status);
    const ana = try api.open.open(.of(memory.ana, .{ .login = "y", .name = "Y" }, sessions.nowMs(api.open.io)));
    try equal(http.Status.forbidden, (try api.call(.post, path, try api.allocator().dupe(u8, &ana), try api.encoded(wire.ImportFile{ .bytes = bytes }))).status);
}

test "Importação: a file is not read for who has no ledger to import into" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    // The guard lets a ledger that is no id through to the route: the answer is of the ledger, not of the file.
    const broken = try api.encoded(wire.ImportFile{ .bytes = "%PDF-1.4 x" });
    for ([_][]const u8{ "review", "confirm" }) |step| {
        const path = try std.fmt.allocPrint(api.allocator(), "/api/v1/ledgers/x/import/{s}", .{step});
        try equal(http.Status.not_found, (try api.call(.post, path, bruno, broken)).status);
    }
}

test "Conflitos: the queue of the server, empty; a transaction held is shown with why" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const path = try api.route("/ledgers/{s}/conflicts", memory.casa);
    const answered = try api.call(.get, path, bruno, "");
    try equal(http.Status.ok, answered.status);
    try equal(@as(usize, 0), (try api.decoded(wire.Conflicts, answered)).held.len);
    try equal(http.Status.unauthorized, (try api.bypass(.get, path, null, "")).status);

    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const kept = if (api.memory.kept) |*replica| replica else return error.NotLoaded;

    const reviewing = @import("application/usecases/review_use_case.zig");
    const use_case: reviewing.ReviewUseCase = .{ .ledger = &kept.ledger };

    const model = @import("domain/ledger.zig").transaction;
    const legs = [_]model.Leg{
        .{ .id = @splat(71), .account = fixture.nubank, .direction = .outgoing, .amount = .of(500) },
        .{ .id = @splat(72), .account = @splat(99), .direction = .incoming, .amount = .of(500) },
    };
    const closed = [_]model.Leg{
        .{ .id = @splat(73), .account = fixture.nubank, .direction = .outgoing, .amount = .of(700) },
        .{ .id = @splat(74), .account = fixture.mercado, .direction = .incoming, .amount = .of(700) },
    };
    const held = [_]model.Transaction{
        .{ .id = @splat(75), .date = .{ .year = 2026, .month = 1, .day = 5 }, .description = "Gone", .legs = &legs },
        .{ .id = @splat(76), .date = .{ .year = 2026, .month = 1, .day = 6 }, .name = "CLOSED", .legs = &closed },
    };
    const found = try wire.conflictsOf(a, try use_case.held(a, &held));
    try equal(wire.Reason.account_deleted, found.held[0].reason);
    try equalText("Gone", found.held[0].description);
    try equal(wire.Reason.month_closed, found.held[1].reason);
    try equalText("CLOSED", found.held[1].description);
}

test "Conflitos: a transaction held is written again or discarded; the month closed is told" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const queue = try api.route("/ledgers/{s}/conflicts", memory.casa);
    const closed_path = try api.route("/ledgers/{s}/closed", memory.casa);

    const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
    try equal(@as(u32, 0), (try api.decoded(screen_wire.Closed, try api.call(.get, closed_path, bruno, ""))).month);
    try equal(http.Status.unauthorized, (try api.bypass(.get, closed_path, null, "")).status);

    const model = @import("domain/ledger.zig").transaction;
    const legs = [_]model.Leg{
        .{ .id = @splat(73), .account = fixture.nubank, .direction = .outgoing, .amount = .of(700) },
        .{ .id = @splat(74), .account = fixture.mercado, .direction = .incoming, .amount = .of(700) },
    };
    const kept = if (api.memory.kept) |*replica| replica else return error.NotLoaded;
    try kept.held.put(.{ .id = @splat(75), .date = .{ .year = 2026, .month = 1, .day = 5 }, .description = "A", .legs = &legs });
    try kept.held.put(.{ .id = @splat(76), .date = .{ .year = 2026, .month = 1, .day = 6 }, .description = "B", .legs = &legs });
    kept.ledger.closed = .{ .year = 2026, .month = 11 };
    const month = try api.decoded(screen_wire.Closed, try api.call(.get, closed_path, bruno, ""));
    try equal(@as(u32, 11), month.month);
    try equal(@as(u32, 2026), month.year);
    kept.ledger.closed = null;

    var text: [36]u8 = undefined;
    const first = @as([16]u8, @splat(75));

    const ids = @import("domain/shared.zig").id;
    const one = try std.fmt.allocPrint(api.allocator(), "{s}/{s}/retry", .{ queue, ids.text(first, &text) });
    try equal(http.Status.ok, (try api.call(.post, one, bruno, "")).status);
    // No longer held: nothing left to do.
    try equal(http.Status.ok, (try api.call(.post, one, bruno, "")).status);
    const second = @as([16]u8, @splat(76));
    const other = try std.fmt.allocPrint(api.allocator(), "{s}/{s}", .{ queue, ids.text(second, &text) });
    try equal(http.Status.ok, (try api.call(.delete, other, bruno, "")).status);
    // Discarded meanwhile, it can't be written again: that is said, not that it was kept.
    const gone = try std.fmt.allocPrint(api.allocator(), "{s}/{s}/retry", .{ queue, ids.text(second, &text) });
    try equal(http.Status.not_found, (try api.call(.post, gone, bruno, "")).status);
    try equal(@as(usize, 0), (try api.decoded(wire.Conflicts, try api.call(.get, queue, bruno, ""))).held.len);

    const broken = try std.fmt.allocPrint(api.allocator(), "{s}/x", .{queue});
    try equal(http.Status.not_found, (try api.call(.delete, broken, bruno, "")).status);
    const retried = try std.fmt.allocPrint(api.allocator(), "{s}/x/retry", .{queue});
    try equal(http.Status.not_found, (try api.call(.post, retried, bruno, "")).status);
}

test "Importação: an invoice goes only to a card, with the last digits of its number; with no account to take it, refused" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const invoice = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, "module/dracma/src/test/fixtures/btg-invoice-2026-12.pdf", api.allocator(), .limited(4 << 20));
    const found = try review(&api, bruno, .{ .bytes = invoice });
    try equal(wire.DocumentKind.invoice, found.kind);
    try equalText("4321", found.digits);
    try equal(@as(usize, 1), found.accounts.len);
    try equal(fixture.btg, found.account);
    _ = try refused(&api, .unprocessable_content, "import.file.required", post(&api, bruno, "/import/confirm", .{}));

    var empty: Api = undefined;
    try empty.init();
    defer empty.deinit();
    const opened = try empty.open.open(.of(memory.bruno, .{ .login = "x", .name = "X" }, sessions.nowMs(empty.open.io)));
    const token = try empty.allocator().dupe(u8, &opened);
    const answered = try post(&empty, token, "/import/review", .{ .bytes = try bytesOf(&empty) });
    try equal(http.Status.unprocessable_content, answered.status);
}
