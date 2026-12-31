const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const book = @import("../book.zig");
const Book = book.Book;
const Id = book.Id;
const d = book.d;
const in = book.in;
const out = book.out;
const fixture = @import("../fixture.zig");
const confirm = @import("domain/importing.zig").confirm;
const documents = @import("domain/importing.zig").document;
const Line = documents.ParsedLine;
const pending = @import("domain/importing.zig").confirm.pending;
const Entry = pending.Entry;
const review = @import("domain/importing.zig").review;
const rules = @import("domain/importing.zig").rule;
const written_changes = @import("domain/importing.zig").confirm.changes;

const steam = fixture.id(4001);
const food = fixture.id(4002);
const gone = fixture.id(4999);

fn document(lines: []const Line) documents.Document {
    var result: documents.Document = .{ .issuer = .flash, .from = d(2026, 10, 1), .to = d(2026, 10, 31), .declared = .zero, .lines = lines };
    result.declared = result.total();
    return result;
}

fn from(issuer: documents.Issuer) documents.Document {
    var result = document(&.{});
    result.issuer = issuer;
    return result;
}

/// The invoice of a card that closed on the 9th, to be paid on the 16th.
fn invoice(lines: []const Line, closing: u8) documents.Document {
    var result = document(lines);
    result.kind = .invoice;
    result.closing = d(2026, 10, closing);
    result.due = d(2026, 10, 16);
    return result;
}

fn line(day: u8, name: []const u8, amount: i64) Line {
    return .{ .date = d(2026, 10, day), .name = name, .amount = .of(amount) };
}

fn saveRule(b: *Book, id: Id, prefix: []const u8, category: Id) !void {
    const saved = try rules.save(&b.ledger.rules, &b.ledger.chart, b.scratch(), .{ .id = id, .prefix = prefix, .category = category });
    try b.ledger.rules.put(saved.done);
}

fn reviewed(b: *Book, sent: documents.Document, account: Id) !review.Review {
    return (try review.review(&b.ledger, b.scratch(), sent, account)).done;
}

/// Confirms and writes, answering the key of the refusal.
fn send(b: *Book, sent: documents.Document, account: Id, entries: []const Entry) !?[]const u8 {
    const spec: confirm.Spec = .{ .document = sent, .account = account, .entries = entries, .source = b.source() };
    switch (try confirm.confirm(&b.ledger, b.scratch(), spec)) {
        .done => |changes| try written_changes.apply(&b.ledger, changes),
        .refused => |refused| return refused.refusal.key,
    }
    return null;
}

test "keys a name by its words" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();

    const keys = @import("domain/importing.zig").history.name_key;
    for ([_][2][]const u8{
        .{ "IFD*PADARIA FICTICIA 03/10", "PADARIA FICTICIA" },
        .{ "Padaria Fictícia", "PADARIA FICTICIA" },
        .{ "Pão da manhã", "PAO DA MANHA" },
        .{ "A B CAFE", "CAFE" },
        .{ "123 / 45", "" },
        .{ "", "" },
    }) |case| try equalText(case[1], try keys.nameKey(a, case[0]));
}

fn refusesRule(b: *Book, spec: rules.Spec, key: []const u8) !void {
    const answer = try rules.save(&b.ledger.rules, &b.ledger.chart, b.scratch(), spec);
    try equalText(key, answer.refused.key);
}

test "keeps one rule by prefix, of an active category" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const market = fixture.market;
    try refusesRule(&b, .{ .id = gone, .prefix = "  ", .category = market }, "rule.prefix.required");
    try refusesRule(&b, .{ .id = gone, .prefix = "ab", .category = market }, "rule.prefix.too_short");
    try refusesRule(&b, .{ .id = gone, .prefix = &@as([81]u8, @splat('x')), .category = market }, "rule.prefix.too_long");
    try saveRule(&b, steam, "STEAM", fixture.games);
    try refusesRule(&b, .{ .id = gone, .prefix = "steam", .category = market }, "rule.prefix.repeated");
    try refusesRule(&b, .{ .id = gone, .prefix = "outra", .category = fixture.expense }, "rule.category.invalid");
    try refusesRule(&b, .{ .id = gone, .prefix = "outra", .category = gone }, "rule.category.invalid");
    try saveRule(&b, food, "  pão de açúcar ", market);
    const a = b.scratch();
    try equalText("PÃO DE AÇÚCAR", (try b.ledger.rules.of(a, "Pão de Açúcar Loja 12")).?.prefix);
    try saveRule(&b, gone, "PÃO", fixture.rent);
    try equalText("PÃO DE AÇÚCAR", (try b.ledger.rules.of(a, " pão de açúcar ")).?.prefix);
    try expect(try b.ledger.rules.of(a, "NETFLIX.COM") == null);
    try equalText("STEAM", (try b.ledger.rules.list(a))[2].prefix);
    const spec: rules.Spec = .{ .id = fixture.id(1), .prefix = "nova", .category = market };
    try equalText("rule.not_found", (try rules.update(&b.ledger.rules, &b.ledger.chart, a, spec)).refused.key);
    const edited = (try rules.update(&b.ledger.rules, &b.ledger.chart, a, .{ .id = steam, .prefix = "steam", .category = market })).done;
    try equalText("STEAM", edited.prefix);
    try equalText("rule.not_found", rules.delete(&b.ledger.rules, fixture.id(1)).refused.key);
    b.ledger.rules.remove(rules.delete(&b.ledger.rules, gone).done);

    const removal = @import("domain/ledger.zig").chart.removal;
    try removal.apply(&b.ledger, a, .{ .account = market });
    try equal(@as(usize, 1), b.ledger.rules.map.count());
}

test "offers the accounts that have a statement" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try equal(fixture.card, (try review.likely(&b.ledger, a, from(.btg))).done);
    try equal((try review.accounts(&b.ledger, a))[0], (try review.likely(&b.ledger, a, from(.flash))).done);
    const refused = try review.review(&b.ledger, a, document(&.{}), fixture.market);
    try equalText("import.account.invalid", refused.refused.key);
    var empty: Book = try .init(gpa);
    defer empty.deinit();
    for ([_]Id{ fixture.bank_a, fixture.bank_b, fixture.card }) |id| empty.ledger.chart.remove(id);
    try equalText("import.account.invalid", (try review.likely(&empty.ledger, a, from(.btg))).refused.key);

    const batches = @import("domain/importing.zig").document.batches;
    var held: batches.Batches = .{};
    defer held.deinit(gpa);
    try equalText("import.batch.gone", held.get(gone).refused.key);
    try held.put(gpa, gone, document(&.{}));
    try equal(documents.Issuer.flash, held.get(gone).done.issuer);
    held.remove(gone);
    try expect(held.get(gone) == .refused);
}

test "suggests by rule, then by what was done before" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    for ([_][]const u8{ "Feira", "Mensal", "Feira" }, [_]Id{ fixture.market, fixture.rent, fixture.market }) |text, category| {
        var spec = try b.draft(d(2026, 9, 5), &.{ out(fixture.bank_a, 100), in(category, 100) });
        spec.name = "LOJA FICTICIA";
        spec.description = text;
        try book.expectDone(try b.create(spec));
    }
    var transfer = try b.draft(d(2026, 9, 6), &.{ out(fixture.bank_a, 100), in(fixture.bank_b, 100) });
    transfer.description = "Transf conta";
    try book.expectDone(try b.create(transfer));
    try saveRule(&b, food, "PADARIA", fixture.games);
    const lines = [_]Line{ line(1, "Loja Fictícia", -5), line(2, "TRANSF CONTA", -5), line(3, "PADARIA UM", -5), line(4, "123", 5) };
    const result = try reviewed(&b, document(&lines), fixture.bank_a);
    try equal(review.Source.history, result.lines[0].source);
    try equal(fixture.market, result.lines[0].category.?);
    try equal(@as(u32, 2), result.lines[0].suggestion.names[0].uses);
    try equalText("Feira", result.lines[0].suggestion.descriptions[0]);
    try equal(fixture.bank_b, result.lines[1].category.?);
    try equal(review.Source.rule, result.lines[2].source);
    try equal(review.Source.none, result.lines[3].source);
    try equal(@as(usize, 0), result.lines[3].targets.len);
}

test "writes all the chosen lines or none" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    try saveRule(&b, food, "PADARIA", fixture.market);
    const lines = [_]Line{ line(5, "PADARIA UM", -1500), line(6, "SALARIO", 9000), line(7, "OUTRA", -200) };
    var sent = document(&lines);
    const account = fixture.bank_a;
    const first: Entry = .{ .index = 0, .category = fixture.market };
    try book.expectKey("import.lines.none", try send(&b, sent, account, &.{}));
    for ([_]i64{ 9, -2 }) |index| try book.expectKey("import.line.gone", try send(&b, sent, account, &.{.{ .index = index }}));
    try book.expectKey("import.category.required", try send(&b, sent, account, &.{ first, .{ .index = 2 } }));
    try book.expectKey("transaction.description.too_long", try longName(&b));
    try book.expectKey("import.account.invalid", try send(&b, sent, fixture.market, &.{first}));
    sent.declared = .of(1);
    try book.expectKey("import.total.mismatch", try send(&b, sent, account, &.{first}));
    sent.declared = sent.total();
    try equal(@as(usize, 0), b.ledger.transactions.all().len);
    try book.expectDone(try send(&b, sent, account, &.{ first, .{ .index = 1, .category = fixture.salary, .description = " Pagamento " } }));
    try equal(@as(u32, 1), b.ledger.rules.map.get(food).?.uses);
    const written = b.ledger.transactions.all();
    try equalText("PADARIA UM", written[0].description.?);
    try equalText("Pagamento", written[1].description.?);
    try equal(fixture.bank_a, written[1].legs[1].account);
    const again = try reviewed(&b, sent, account);
    try equal(review.Status.duplicate, again.lines[0].status);
    try equal(review.Status.new, again.lines[2].status);
    try book.expectKey("import.line.not_new", try send(&b, sent, account, &.{first}));
    b.ledger.close(.{ .year = 2026, .month = 10 });
    try equal(review.Status.closed, (try reviewed(&b, sent, account)).lines[2].status);
}

fn longName(b: *Book) !?[]const u8 {
    const lines = [_]Line{line(1, "LOJA", -1)};
    const typed: [81]u8 = @splat('n');
    return send(b, document(&lines), fixture.bank_a, &.{.{ .index = 0, .category = fixture.market, .description = &typed }});
}

test "links the line to an item of a project" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const works = fixture.id(3001);

    const projects = @import("domain/projects.zig").project;
    try b.ledger.projects.putProject((try projects.save(&b.ledger.projects, b.scratch(), works, "Obras")).done);
    const sent = document(&.{line(5, "TINTAS FICTICIAS", -700)});
    var entry: Entry = .{ .index = 0, .category = fixture.market, .link = .{ .fresh = .{ .project = gone, .id = gone } } };
    try book.expectKey("project.not_found", try send(&b, sent, fixture.bank_a, &.{entry}));
    entry.link = .{ .fresh = .{ .project = works, .id = gone } };
    try book.expectDone(try send(&b, sent, fixture.bank_a, &.{entry}));
    try equal(@as(i64, 700), b.ledger.projects.items.get(gone).?.expected.cents);
    try equal(gone, b.ledger.transactions.all()[0].legs[1].item.?);
}

/// A purchase on the card of the items "Fone" and "Cabo".
fn gadgets(b: *Book) !Id {
    const legs = [_]book.Leg{ out(fixture.card, 5000), book.item(in(fixture.games, 3000), "Fone"), book.item(in(fixture.games, 2000), "Cabo") };
    const spec = try b.draft(d(2026, 8, 20), &legs);
    try book.expectDone(try b.create(spec));
    return spec.id;
}

test "gives back items of a purchase, more than once" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const bought = try gadgets(&b);
    const sent = document(&.{ line(3, "ESTORNO", 1000), line(4, "ESTORNO", 500) });
    const offered = (try reviewed(&b, sent, fixture.card)).lines[0].targets;
    try equal(@as(usize, 2), offered.len);
    try equalText("Fone", offered[0].item.?);
    var lost = offered[0];
    lost.purchase = gone;
    try book.expectKey("import.reversal.gone", try send(&b, sent, fixture.card, &.{.{ .index = 0, .target = lost }}));
    try book.expectDone(try send(&b, sent, fixture.card, &.{ .{ .index = 0, .target = offered[0] }, .{ .index = 1, .target = offered[0] } }));
    try equal(@as(usize, 7), b.get(bought).legs.len);
    for ((try reviewed(&b, sent, fixture.card)).lines) |each| try equal(review.Status.duplicate, each.status);
    const more = document(&.{line(5, "ESTORNO", 100)});
    try book.expectDone(try send(&b, more, fixture.card, &.{.{ .index = 0, .target = offered[1] }}));
    try equal(@as(usize, 9), b.get(bought).legs.len);
}

test "a credit over a purchase with a refund that names no item is refused, and nothing is lost" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const bought = try gadgets(&b);
    try book.expectDone(try b.reverse(bought, &.{}, &.{.{ .item = "Fone", .amount = .of(100), .day = d(2026, 9, 1) }}));
    var old = b.get(bought);
    const legs = try b.scratch().dupe(book.Leg, old.legs);
    for (legs) |*leg| {
        if (leg.kind == .refund) leg.memo = null;
    }
    old.legs = legs;
    try b.ledger.transactions.put(old);
    const sent = document(&.{line(3, "ESTORNO", 1000)});
    const offered = (try reviewed(&b, sent, fixture.card)).lines[0].targets;
    try book.expectKey("transaction.refund.item", try send(&b, sent, fixture.card, &.{.{ .index = 0, .target = offered[0] }}));
    try equal(@as(usize, 5), b.get(bought).legs.len);
}

test "gives back an installment not reversed yet" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const bought = try b.buy(1500, .{ .total = 3 }, d(2026, 8, 20));
    _ = try b.pay(1500, d(2026, 10, 30));
    try book.expectDone(try b.reverse(bought, &.{.{ .installment = 1, .day = d(2026, 9, 1) }}, &.{}));
    const sent = document(&.{ line(3, "ESTORNO", 500), line(4, "ESTORNO", 500) });
    const offered = (try reviewed(&b, sent, fixture.card)).lines[0].targets;
    try equal(@as(usize, 2), offered.len);
    try equal(@as(u16, 3), offered[0].installment);
    try equal(d(2026, 10, 20), offered[0].day);
    const twice = [_]Entry{ .{ .index = 0, .target = offered[1] }, .{ .index = 1, .target = offered[1] } };
    try book.expectKey("import.reversal.gone", try send(&b, sent, fixture.card, &twice));
    try book.expectDone(try send(&b, sent, fixture.card, &.{.{ .index = 0, .target = offered[1] }}));
    try equal(.partial, b.get(bought).status());
    try expect(b.get(bought).reversed(2) and b.get(bought).reversed(1) and !b.get(bought).reversed(3));
    b.ledger.close(.{ .year = 2026, .month = 9 });
    const late = document(&.{line(6, "ESTORNO", 500)});
    const left = (try reviewed(&b, late, fixture.card)).lines[0].targets;
    try equal(@as(usize, 1), left.len);
}

test "tells apart what only looks alike" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try saveRule(&b, food, "PADARIA", fixture.market);
    const account = fixture.bank_a;
    var spec = try b.draft(d(2026, 10, 5), &.{ out(account, 60), out(account, 40), in(fixture.market, 100) });
    spec.name = "PADARIA UM";
    try book.expectDone(try b.create(spec));
    var old = try b.draft(d(2024, 1, 5), &.{ out(account, 1), in(fixture.market, 1) });
    old.name = "ANTIGA";
    try book.expectDone(try b.create(old));
    const sent = document(&.{ line(5, "PADARIA DOIS", -100), line(5, "PADARIA UM", -100), line(6, "PADARIA UM", -100) });
    const result = try reviewed(&b, sent, account);
    for (result.lines, [_]review.Status{ .new, .duplicate, .new }) |each, status| try equal(status, each.status);
    try expect(try review.review(&b.ledger, a, sent, gone) == .refused);
    var declared = sent;
    declared.declared = .of(1);
    const to_rent: []const Entry = &.{.{ .index = 0, .category = fixture.rent }};
    var confirmed: confirm.Spec = .{ .document = declared, .account = account, .entries = to_rent, .source = b.source() };
    confirmed.accept_difference = true;
    try written_changes.apply(&b.ledger, (try confirm.confirm(&b.ledger, a, confirmed)).done);
    // The rule was applied to the line, though another category was chosen for it.
    try equal(@as(u32, 1), b.ledger.rules.map.get(food).?.uses);
}

test "reads a history written in odd ways" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const history = @import("domain/importing.zig").history;
    const day = d(2026, 9, 5);
    const money = [_]book.Leg{ out(fixture.bank_b, 1), in(fixture.card, 1) };
    const own = [_]book.Leg{out(fixture.bank_a, 1)};
    try b.ledger.transactions.put(.{ .id = steam, .date = day, .name = "Curiosa", .legs = &money });
    try b.ledger.transactions.put(.{ .id = food, .date = day, .name = "Curiosa", .legs = &own });
    const index: history.Index = try .init(&b.ledger, b.scratch());
    const found = try index.suggest(b.scratch(), fixture.bank_a, "Curiosa");
    try expect((try index.suggest(b.scratch(), fixture.bank_a, "Nunca vista")).category == null);
    try equal(fixture.bank_b, found.category.?);
    try equal(@as(usize, 0), found.descriptions.len);
}

test "offers an installment once, whole before items" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const card = fixture.card;
    const legs = [_]book.Leg{ out(card, 600), out(card, 400), book.item(in(fixture.games, 700), "Fone"), book.item(in(fixture.games, 300), "Cabo") };
    const split = try b.draft(d(2026, 8, 20), &legs);
    try book.expectDone(try b.create(split));
    _ = try gadgets(&b);
    _ = try b.buy(700, .{ .total = 2 }, d(2026, 9, 20));
    const offered = (try reviewed(&b, document(&.{line(3, "ESTORNO", 350)}), card)).lines[0].targets;
    try expect(offered[0].item == null and offered[offered.len - 1].item != null);
}

test "takes an invoice only into a card, and gives it the days it lacks" {
    var b = try Book.init(gpa);
    defer b.deinit();
    const a = b.scratch();
    const sent = invoice(&.{line(2, "MERCADO", -1000)}, 9);
    try equal(fixture.card, (try review.likely(&b.ledger, a, sent)).done);
    const bank = (try review.accounts(&b.ledger, a))[0];
    try equalText("import.account.invalid", (try review.review(&b.ledger, a, sent, bank)).refused.key);
    const first = try reviewed(&b, sent, fixture.card);
    const known = b.ledger.chart.get(fixture.card);

    const cycle = @import("domain/importing.zig").review.cycle;
    const expected: cycle.State = if (known.closing_day == null and known.due_day == null) .fill else first.cycle.?.state;
    try equal(expected, first.cycle.?.state);
    var card = known.*;
    card.closing_day = null;
    card.due_day = null;
    try b.ledger.chart.put(card);
    try equal(cycle.State.fill, (try reviewed(&b, sent, fixture.card)).cycle.?.state);
    try expect(try send(&b, sent, fixture.card, &.{.{ .index = 0, .category = fixture.market }}) == null);
    try equal(@as(?u8, 9), b.ledger.chart.get(fixture.card).closing_day);
    try equal(@as(?u8, 16), b.ledger.chart.get(fixture.card).due_day);
    try equal(cycle.State.same, (try reviewed(&b, sent, fixture.card)).cycle.?.state);
    const again = invoice(&.{line(3, "PADARIA", -500)}, 9);
    try expect(try send(&b, again, fixture.card, &.{.{ .index = 0, .category = fixture.market }}) == null);
    try equal(cycle.State.differs, (try reviewed(&b, invoice(&.{}, 8), fixture.card)).cycle.?.state);
    // A day that is there and one that is not: it fills.
    card.closing_day = 9;
    try b.ledger.chart.put(card);
    try equal(cycle.State.fill, (try reviewed(&b, sent, fixture.card)).cycle.?.state);
    // A statement shows no days, and an invoice may show only one.
    try expect((try reviewed(&b, document(&.{}), fixture.card)).cycle == null);
    var half = sent;
    half.due = null;
    try expect((try reviewed(&b, half, fixture.card)).cycle == null);
    half.closing = null;
    try expect((try reviewed(&b, half, fixture.card)).cycle == null);
}

test "finds the lines of an invoice already written on days out of its cycle" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const before: Line = .{ .date = d(2026, 8, 20), .name = "LOJA FICTICIA (01/03)", .amount = .of(-1000) };
    const after: Line = .{ .date = d(2026, 11, 2), .name = "IOF", .amount = .of(-10) };
    const sent = invoice(&.{ before, line(5, "MERCADO", -500), after }, 9);
    const entries = [_]Entry{ .{ .index = 0, .category = fixture.market }, .{ .index = 1, .category = fixture.market }, .{ .index = 2, .category = fixture.market } };
    try book.expectDone(try send(&b, sent, fixture.card, &entries));
    for ((try reviewed(&b, sent, fixture.card)).lines) |found| try equal(review.Status.duplicate, found.status);
}

test "cuts the name of the bank that is too long, and knows its line again" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const tail: [70][2]u8 = @splat("á".*);
    const long = "Pagamento de fornecedor " ++ @as(*const [140]u8, @ptrCast(&tail));
    const sent = document(&.{line(3, long, -500)});
    try book.expectDone(try send(&b, sent, fixture.bank_a, &.{.{ .index = 0, .category = fixture.market }}));
    try equalText(long[0 .. 24 + 2 * 56], b.ledger.transactions.all()[0].name.?);
    try equal(review.Status.duplicate, (try reviewed(&b, sent, fixture.bank_a)).lines[0].status);
}

test "suggests no inactive category, of a rule or of the history" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    for ([_]Id{ fixture.games, fixture.games, fixture.rent }) |category| {
        var spec = try b.draft(d(2026, 9, 5), &.{ out(fixture.bank_a, 100), in(category, 100) });
        spec.name = "LOJA FICTICIA";
        try book.expectDone(try b.create(spec));
    }
    try saveRule(&b, food, "PADARIA", fixture.games);
    var games = b.ledger.chart.get(fixture.games).*;
    games.inactive = true;
    try b.ledger.chart.put(games);
    const sent = document(&.{ line(1, "LOJA FICTICIA", -5), line(2, "PADARIA UM", -5) });
    const result = try reviewed(&b, sent, fixture.bank_a);
    try equal(fixture.rent, result.lines[0].category.?);
    try equalText("Compra", result.lines[0].suggestion.descriptions[0]);
    try expect(result.lines[1].category == null);
    try equal(review.Source.none, result.lines[1].source);
    // The rule keeps the category it has, but another can't take it; one deleted is of no account.
    const kept: rules.Spec = .{ .id = food, .prefix = "PADARIA", .category = fixture.games, .note = "Pão" };
    try equal(fixture.games, (try rules.update(&b.ledger.rules, &b.ledger.chart, b.scratch(), kept)).done.category.?);
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .category = gone }, "rule.category.invalid");
    try refusesRule(&b, .{ .id = gone, .prefix = "outra", .category = fixture.games }, "rule.category.invalid");
    try b.ledger.rules.put(.{ .id = food, .prefix = "PADARIA", .note = "Pão" });
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .category = fixture.games }, "rule.category.invalid");
    try b.ledger.rules.put(.{ .id = food, .prefix = "PADARIA", .category = gone });
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .category = gone }, "rule.category.invalid");
}

test "a rule gives a description, a category and a note, each if it has it, and at least one" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const a = b.scratch();
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA" }, "rule.empty");
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .description = "  ", .note = " " }, "rule.empty");
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .description = &@as([81]u8, @splat('x')) }, "transaction.description.too_long");
    try refusesRule(&b, .{ .id = food, .prefix = "PADARIA", .note = &@as([501]u8, @splat('x')) }, "transaction.annotation.too_long");

    const full: rules.Spec = .{ .id = food, .prefix = "PADARIA", .category = fixture.market, .description = " Pão ", .note = " Café da manhã " };
    try b.ledger.rules.put((try rules.save(&b.ledger.rules, &b.ledger.chart, a, full)).done);
    const noted: rules.Spec = .{ .id = steam, .prefix = "LOJA", .note = "Conferir" };
    try b.ledger.rules.put((try rules.save(&b.ledger.rules, &b.ledger.chart, a, noted)).done);
    var spec = try b.draft(d(2026, 9, 5), &.{ out(fixture.bank_a, 100), in(fixture.rent, 100) });
    spec.name = "LOJA FICTICIA";
    spec.description = "Feira";
    try book.expectDone(try b.create(spec));

    const sent = document(&.{ line(1, "PADARIA UM", -5), line(2, "LOJA FICTICIA", -7), line(3, "OUTRA", -9) });
    const found = (try reviewed(&b, sent, fixture.bank_a)).lines;
    try equalText("Pão", found[0].described().?);
    try equalText("Café da manhã", found[0].note().?);
    try equalText("PADARIA", found[0].prefix());
    // Without a category or a description of its own, the rule leaves them to the history.
    try equal(review.Source.history, found[1].source);
    try equal(fixture.rent, found[1].category.?);
    try equalText("Feira", found[1].described().?);
    try equalText("Conferir", found[1].note().?);
    try expect(found[2].described() == null and found[2].note() == null);
    try equalText("", found[2].prefix());

    const entries = [_]Entry{ .{ .index = 0, .category = fixture.market, .description = "Outra" }, .{ .index = 1, .category = fixture.rent } };
    try book.expectDone(try send(&b, sent, fixture.bank_a, &entries));
    const written = b.ledger.transactions.all();
    try equalText("Outra", written[written.len - 2].description.?);
    try equalText("Café da manhã", written[written.len - 2].note.?);
    try equalText("Conferir", written[written.len - 1].note.?);
    for ([_]Id{ food, steam }) |id| try equal(@as(u32, 1), b.ledger.rules.map.get(id).?.uses);

    // The category deleted leaves the rule with what else it gives.
    b.ledger.rules.removeCategories(&.{fixture.market});
    try expect(b.ledger.rules.map.get(food).?.category == null);
    try equalText("Pão", b.ledger.rules.map.get(food).?.description.?);
}

test "a prefix typed in parts serves the name composed, and the other way round" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    try saveRule(&b, food, "Pa\u{303}o", fixture.market);
    try equalText("PÃO", b.ledger.rules.map.get(food).?.prefix);
    try expect(try b.ledger.rules.of(b.scratch(), "pa\u{303}o quente") != null);
}

test "offers nothing to give back of an archived project, nor past what was paid" {
    var b: Book = try .init(gpa);
    defer b.deinit();
    const bought = try gadgets(&b);
    try book.expectDone(try b.reverse(bought, &.{}, &.{.{ .item = "Fone", .amount = .of(100), .day = d(2026, 9, 1) }}));
    const whole = document(&.{line(3, "ESTORNO", 5000)});
    try equal(@as(usize, 0), (try reviewed(&b, whole, fixture.card)).lines[0].targets.len);
    const part = document(&.{line(3, "ESTORNO", 1000)});
    try equal(@as(usize, 2), (try reviewed(&b, part, fixture.card)).lines[0].targets.len);

    const works = fixture.id(3001);
    const store = &b.ledger.projects;
    try store.putProject(.{ .id = works, .name = "Obras" });
    try store.putItem(.{ .id = gone, .project = works, .account = fixture.games, .description = "Fone", .expected = .of(1) });
    var stored = b.get(bought);
    const legs = try b.scratch().dupe(book.Leg, stored.legs);
    legs[1].item = gone;
    stored.legs = legs;
    try b.ledger.transactions.put(stored);
    try store.archive(.{ .project = works, .on = d(2026, 9, 30) });
    try equal(@as(usize, 0), (try reviewed(&b, part, fixture.card)).lines[0].targets.len);
}
