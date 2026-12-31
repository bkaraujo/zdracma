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
const entries = @import("domain/projects/entry.zig");
const items = @import("domain/projects/item.zig");
const links = @import("domain/projects/link.zig");
const projects = @import("domain/projects/project.zig");
const reports = @import("domain/projects/report.zig");

const works = fixture.id(3001);
const party = fixture.id(3002);
const events = fixture.id(3101);
const paint = fixture.id(3201);
const floor = fixture.id(3202);
const gone = fixture.id(3999);

/// A book with the projects "Obras" and "Festa", the items "Tinta" and "Piso" of the first.
fn worksBook() !Book {
    var b: Book = try .init(gpa);
    errdefer b.deinit();
    const store = &b.ledger.projects;
    try store.putProject((try projects.save(store, b.scratch(), works, "Obras")).done);
    try store.putProject((try projects.save(store, b.scratch(), party, "Festa")).done);
    for ([_]items.Spec{
        .{ .id = paint, .project = works, .account = fixture.market, .description = " Tinta ", .expected = .of(500) },
        .{ .id = floor, .project = works, .account = fixture.rent, .description = "Piso", .expected = .of(900) },
    }) |spec| try store.putItem((try items.create(&b.ledger, b.scratch(), spec)).done);
    return b;
}

test "names projects and groups apart" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const store = &b.ledger.projects;
    try equalText("project.name.required", (try projects.save(store, a, gone, "  ")).refused.key);
    try equalText("project.name.too_long", (try projects.save(store, a, gone, &@as([61]u8, @splat('g')))).refused.key);
    try equalText("project.name.repeated", (try projects.save(store, a, gone, "OBRAS")).refused.key);
    try equalText("project.not_found", (try projects.rename(store, a, gone, "Novo")).refused.key);
    try equalText("Obras", (try projects.rename(store, a, works, "Obras")).done.name);
    try equalText("project.group.name.required", (try projects.saveGroup(store, a, events, " ")).refused.key);
    try equalText("project.group.name.too_long", (try projects.saveGroup(store, a, events, &@as([61]u8, @splat('g')))).refused.key);
    try store.putGroup((try projects.saveGroup(store, a, events, " Eventos ")).done);
    try equalText("project.group.name.repeated", (try projects.saveGroup(store, a, gone, "EVENTOS")).refused.key);
    try equalText("project.group.not_found", (try projects.renameGroup(store, a, gone, "x")).refused.key);
    try equalText("Festas", (try projects.renameGroup(store, a, events, "Festas")).done.name);
    try equalText("project.not_found", projects.assign(store, gone, events).refused.key);
    try equalText("project.group.not_found", projects.assign(store, works, gone).refused.key);
    try store.putProject(projects.assign(store, works, events).done);
    try equal(events, (try projects.save(store, a, works, "Obra")).done.group.?);
    const listed = try projects.sorted(a, @TypeOf(store.projects.values()[0]), store.projects.values());
    try equalText("Festa", listed[0].name);
    try equalText("project.group.not_found", projects.deleteGroup(store, gone).refused.key);
    store.removeGroup(projects.deleteGroup(store, events).done);
    try expect(store.projects.get(works).?.group == null);
    try equal(@as(?Id, null), projects.assign(store, works, null).done.group);
    try equalText("project.not_found", projects.delete(store, gone).refused.key);
    try equal(works, projects.delete(store, works).done);
}

fn refusedItem(b: *Book, spec: items.Spec, key: []const u8) !void {
    try equalText(key, (try items.create(&b.ledger, b.scratch(), spec)).refused.key);
}

test "asks of an item a description, a value and an account of expense" {
    var b = try worksBook();
    defer b.deinit();
    var spec: items.Spec = .{ .id = gone, .project = works, .account = fixture.market, .description = "  ", .expected = .of(1) };
    try refusedItem(&b, spec, "project.item.description.required");
    spec.description = "d";
    try refusedItem(&b, spec, "project.item.description.too_short");
    spec.description = &@as([81]u8, @splat('d'));
    try refusedItem(&b, spec, "project.item.description.too_long");
    spec.description = "ok";
    spec.expected = .of(0);
    try refusedItem(&b, spec, "project.item.expected.invalid");

    const money = @import("domain/shared.zig").money;
    spec.expected = .of(money.max_leg.cents + 1);
    try refusedItem(&b, spec, "project.item.expected.too_large");
    spec.expected = .of(1);
    for ([_]Id{ fixture.bank_a, fixture.expense }) |account| {
        spec.account = account;
        try refusedItem(&b, spec, "project.item.account.invalid");
    }
    spec.account = fixture.market;
    spec.project = gone;
    try refusedItem(&b, spec, "project.not_found");
    try equalText("project.item.not_found", (try items.update(&b.ledger, b.scratch(), spec)).refused.key);
    spec.id = paint;
    const updated = (try items.update(&b.ledger, b.scratch(), spec)).done;
    try equal(works, updated.project);
    spec.description = "";
    try expect((try items.update(&b.ledger, b.scratch(), spec)) == .refused);
    try equalText("project.item.not_found", items.delete(&b.ledger, gone).refused.key);
    try equal(paint, items.delete(&b.ledger, paint).done);
}

fn write(b: *Book, change: entries.Change, rows: []const links.Row) !?[]const u8 {
    switch (try entries.entry(&b.ledger, b.scratch(), .{ .change = change, .rows = rows })) {
        .done => |linked| try entries.apply(&b.ledger, linked),
        .refused => |refused| return refused.key,
    }
    return null;
}

fn onItem(account: Id, project: Id, item: ?Id) links.Row {
    return .{ .account = account, .link = .{ .on = .{ .project = project, .item = item } } };
}

fn fresh(account: Id, memo: ?[]const u8, id: Id) links.Row {
    return .{ .account = account, .memo = memo, .link = .{ .fresh = .{ .project = works, .id = id } } };
}

test "takes only an item of the project of the row" {
    var b = try worksBook();
    defer b.deinit();
    const spec = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 1000), in(fixture.market, 1000) });
    const create: entries.Change = .{ .create = spec };
    try book.expectKey("transaction.item.project", try write(&b, create, &.{onItem(fixture.market, party, paint)}));
    try book.expectKey("transaction.item.project", try write(&b, create, &.{onItem(fixture.market, works, gone)}));
    try book.expectKey("transaction.item.required", try write(&b, create, &.{onItem(fixture.market, works, null)}));
    try book.expectKey("project.not_found", try write(&b, create, &.{onItem(fixture.market, gone, paint)}));
    try book.expectKey("project.not_found", try write(&b, create, &.{
        .{ .account = fixture.market, .link = .{ .fresh = .{ .project = gone, .id = gone } } },
    }));
    try book.expectKey("project.item.no_expense", try write(&b, create, &.{fresh(fixture.bank_a, null, gone)}));
    try equal(@as(usize, 0), b.ledger.transactions.all().len);
    try book.expectDone(try write(&b, create, &.{onItem(fixture.market, works, paint)}));
    try expect(b.get(spec.id).legs[0].item == null);
    try equal(paint, b.get(spec.id).legs[1].item.?);
    try book.expectDone(try b.reverse(spec.id, &.{.{ .installment = 0, .day = d(2027, 2, 1) }}, &.{}));
    try equal(paint, b.get(spec.id).legs[3].item.?);
    const change: entries.Change = .{ .update = .{ .id = gone, .description = "x", .legs = spec.legs, .source = b.source() } };
    try expect(try write(&b, change, &.{}) != null);
}

test "makes one new item of the rows of a project and memo" {
    var b = try worksBook();
    defer b.deinit();
    const made = fixture.id(3300);
    const legs = [_]book.Leg{
        out(fixture.bank_a, 130),
        book.item(in(fixture.market, 60), "Reforma"),
        book.item(in(fixture.rent, 40), "Reforma"),
        in(fixture.games, 30),
    };
    const spec = try b.draft(d(2027, 1, 5), &legs);
    try book.expectDone(try write(&b, .{ .create = spec }, &.{
        fresh(fixture.market, "Reforma", made),
        fresh(fixture.rent, "Reforma", gone),
        fresh(fixture.games, null, fixture.id(3301)),
    }));
    const item = b.ledger.projects.items.get(made).?;
    try equal(fixture.market, item.account);
    try equal(@as(i64, 100), item.expected.cents);
    try equalText("Reforma", item.description);
    try equalText("Compra", b.ledger.projects.items.get(fixture.id(3301)).?.description);
    var long = try b.draft(d(2027, 1, 6), &.{ out(fixture.bank_a, 5), in(fixture.market, 5) });
    long.description = &@as([79]u8, @splat('a'));
    try book.expectDone(try write(&b, .{ .create = long }, &.{fresh(fixture.market, null, fixture.id(3302))}));
    try equal(@as(usize, 79), b.ledger.projects.items.get(fixture.id(3302)).?.description.len);
    var back = try b.draft(d(2027, 1, 7), &.{ out(fixture.market, 5), in(fixture.bank_a, 5) });
    back.description = "Volta";
    try book.expectKey("project.item.no_expense", try write(&b, .{ .create = back }, &.{fresh(fixture.market, null, gone)}));
}

test "keeps the items of closed legs" {
    var b = try worksBook();
    defer b.deinit();
    var spec = try b.draft(d(2026, 11, 10), &.{ out(fixture.card, 300), in(fixture.market, 300) });
    spec.plan = .{ .total = 3 };
    try book.expectDone(try write(&b, .{ .create = spec }, &.{onItem(fixture.market, works, floor)}));
    b.ledger.close(.{ .year = 2026, .month = 11 });
    const stored = b.get(spec.id);
    const update: entries.Change = .{ .update = .{ .id = spec.id, .description = "Compra", .legs = stored.legs, .source = b.source() } };
    for ([_][]const links.Row{ &.{}, &.{onItem(fixture.market, works, paint)}, &.{fresh(fixture.market, null, gone)} }) |rows| {
        try book.expectKey("ledger.closed", try write(&b, update, rows));
    }
    try book.expectDone(try write(&b, update, &.{onItem(fixture.market, works, floor)}));
}

test "reports what is expected and used by item and group" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const first = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 100), in(fixture.market, 100) });
    var second = try b.draft(d(2027, 2, 5), &.{ out(fixture.bank_a, 50), in(fixture.market, 50) });
    second.realized = false;
    var third = try b.draft(d(2027, 2, 5), &.{ out(fixture.bank_a, 7), in(fixture.games, 7) });
    third.description = "Antes";
    for ([_]@TypeOf(first){ first, second }) |spec| {
        try book.expectDone(try write(&b, .{ .create = spec }, &.{onItem(fixture.market, works, paint)}));
    }
    try book.expectDone(try write(&b, .{ .create = third }, &.{ onItem(fixture.games, works, paint), onItem(fixture.bank_a, works, paint) }));
    const report = try reports.report(&b.ledger, a, works);
    try equal(@as(usize, 2), report.lines.len);
    try equal(@as(u32, 3), report.lines[0].entries);
    try equal(@as(i64, 107), report.lines[0].used.cents);
    try equal(@as(i64, 1400), report.expected.cents);
    try equal(@as(u32, 3), report.transactions);
    try equal(@as(usize, 2), report.groups.len);
    try equal(@as(i64, 7), report.groups[0].spent.cents);
    try equal(@as(i64, 1400), report.groups[1].expected.cents);
    try equal(@as(i64, 100), report.groups[1].spent.cents);
    const january = try reports.spending(&b.ledger, a, works, .{ .year = 2027, .month = 1 });
    try equal(@as(usize, 1), january.len);
    const listed = try reports.entries(&b.ledger, a, paint);
    try equal(third.id, listed[1].transaction.id);
    try equal(@as(i64, 100), listed[0].value.cents);
    try equal(@as(usize, 0), (try reports.report(&b.ledger, a, party)).groups.len);
}

test "leaves the legs without project when an item goes" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const spec = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 100), in(fixture.market, 100) });
    try book.expectDone(try write(&b, .{ .create = spec }, &.{onItem(fixture.market, works, paint)}));
    try equalText("project.item.not_found", (try items.unlink(&b.ledger, a, gone, spec.id)).refused.key);
    try expect((try items.unlink(&b.ledger, a, paint, gone)).done == null);
    try expect((try items.unlink(&b.ledger, a, floor, spec.id)).done == null);
    try expect((try items.unlink(&b.ledger, a, paint, spec.id)).done.?.legs[1].item == null);

    const removal = @import("domain/ledger.zig").chart.removal;
    try removal.apply(&b.ledger, a, .{ .account = fixture.rent, .rebase = fixture.market });
    try equal(@as(usize, 1), b.ledger.projects.items.count());
    try items.removeProject(&b.ledger, a, works);
    try equal(@as(usize, 0), b.ledger.projects.items.count());
    try expect(b.get(spec.id).legs[1].item == null);
}

test "follows reversals when the items change" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    var spec = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 100), in(fixture.market, 100) });
    spec.name = "PADARIA";
    try book.expectDone(try write(&b, .{ .create = spec }, &.{onItem(fixture.market, works, paint)}));
    try book.expectDone(try b.reverse(spec.id, &.{.{ .installment = 0, .day = d(2027, 2, 1) }}, &.{}));
    const update: entries.Change = .{ .update = .{ .id = spec.id, .description = null, .legs = b.get(spec.id).legs[0..2], .source = b.source() } };
    try book.expectDone(try write(&b, update, &.{fresh(fixture.market, null, gone)}));
    try equalText("PADARIA", b.ledger.projects.items.get(gone).?.description);
    try equal(gone, b.get(spec.id).legs[3].item.?);
    try equal(@as(i64, 0), (try reports.report(&b.ledger, a, works)).groups[0].spent.cents);
    try equal(@as(i64, 0), (try reports.entries(&b.ledger, a, gone))[0].value.cents);
    try equal(@as(usize, 0), (try reports.entries(&b.ledger, a, floor)).len);
    var lost = b.get(spec.id);
    lost.id = fixture.id(3500);
    lost.legs = &.{.{ .id = paint, .account = fixture.market, .direction = .incoming, .amount = .of(1), .realized = true, .item = fixture.id(3999 + 1) }};
    lost.description = null;
    lost.name = null;
    try b.ledger.transactions.put(lost);
    try equalText("", b.get(lost.id).shown());
    try equal(@as(u32, 1), (try reports.report(&b.ledger, a, works)).transactions);
}

test "mixes new and old items of one memo, and orders what ties" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const legs = [_]book.Leg{ out(fixture.bank_a, 70), book.item(in(fixture.market, 40), "Obra"), book.item(in(fixture.rent, 30), "Obra") };
    const spec = try b.draft(d(2027, 1, 5), &legs);
    try book.expectDone(try write(&b, .{ .create = spec }, &.{
        .{ .account = fixture.market, .memo = "Obra", .link = .{ .on = .{ .project = works, .item = paint } } },
        fresh(fixture.rent, "Obra", gone),
    }));
    try equal(@as(i64, 30), b.ledger.projects.items.get(gone).?.expected.cents);
    const twin = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 1), in(fixture.market, 1) });
    try book.expectDone(try write(&b, .{ .create = twin }, &.{onItem(fixture.market, works, paint)}));
    try equal(spec.id, (try reports.entries(&b.ledger, a, paint))[0].transaction.id);
    const store = &b.ledger.projects;
    var renamed = store.items.get(paint).?;
    renamed.written = 0;
    try store.putItem(renamed);
    try equal(@as(u64, 1), store.items.get(paint).?.written);
    try store.putProject(.{ .id = gone, .name = "Óbras" });
    const listed = try projects.sorted(a, @TypeOf(store.projects.values()[0]), store.projects.values());
    try equal(works, listed[1].id);
    try equal(gone, listed[2].id);
}

test "an archived project is read only, out of reach of items and entries, until reopened" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const store = &b.ledger.projects;
    const spec = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 1000), in(fixture.market, 1000) });
    try book.expectDone(try write(&b, .{ .create = spec }, &.{onItem(fixture.market, works, paint)}));
    try equalText("project.not_found", projects.archive(store, gone, d(2027, 2, 1)).refused.key);
    try equalText("project.not_found", projects.reopen(store, gone).refused.key);
    try equalText("project.not_archived", projects.reopen(store, works).refused.key);
    try store.archive(projects.archive(store, works, d(2027, 2, 1)).done);
    try expect(store.isArchived(works) and !store.itemArchived(gone));
    try equalText("project.archived", projects.archive(store, works, d(2027, 2, 2)).refused.key);
    try equalText("project.archived", (try projects.rename(store, a, works, "Reforma")).refused.key);
    try equalText("project.archived", projects.assign(store, works, null).refused.key);
    try equalText("project.archived", projects.delete(store, works).refused.key);
    try equalText("project.not_found", projects.delete(store, gone).refused.key);
    const item: items.Spec = .{ .id = gone, .project = works, .account = fixture.market, .description = "Massa", .expected = .of(5) };
    try equalText("project.archived", (try items.create(&b.ledger, a, item)).refused.key);
    var changed = item;
    changed.id = paint;
    try equalText("project.archived", (try items.update(&b.ledger, a, changed)).refused.key);
    try equalText("project.archived", items.delete(&b.ledger, paint).refused.key);
    try equalText("project.item.not_found", items.delete(&b.ledger, gone).refused.key);
    try equalText("project.archived", (try items.unlink(&b.ledger, a, paint, spec.id)).refused.key);
    const update: entries.Change = .{ .update = .{ .id = spec.id, .description = "Outra", .legs = spec.legs, .source = b.source() } };
    try book.expectKey("project.archived", try write(&b, update, &.{}));
    try equalText("project.archived", @import("domain/ledger.zig").transaction.creation.delete(&b.ledger, spec.id).refused.key);
    const other = try b.draft(d(2027, 1, 6), &.{ out(fixture.bank_a, 10), in(fixture.market, 10) });
    try book.expectKey("project.archived", try write(&b, .{ .create = other }, &.{onItem(fixture.market, works, floor)}));
    try book.expectKey("project.archived", try write(&b, .{ .create = other }, &.{fresh(fixture.market, null, gone)}));
    try store.archive(projects.reopen(store, works).done);
    try expect(!store.isArchived(works));
    try book.expectDone(try write(&b, update, &.{}));
}

test "an edit takes a leg out of its item, keeps the one sent as stored, and the reversals follow" {
    var b = try worksBook();
    defer b.deinit();
    const spec = try b.draft(d(2027, 1, 5), &.{ out(fixture.bank_a, 100), in(fixture.market, 100) });
    try book.expectDone(try b.create(spec));
    const id = spec.id;
    try book.expectDone(try b.reverse(id, &.{.{ .installment = 0, .day = d(2027, 2, 1) }}, &.{}));
    var legs = [_]book.Leg{ out(fixture.bank_a, 100), in(fixture.market, 100) };
    legs[1].item = paint;
    try book.expectDone(try b.update(id, &legs));
    try equal(paint, b.get(id).legs[1].item.?);
    try equal(paint, b.get(id).legs[3].item.?);
    // The same leg, sent by one who doesn't know of items.
    legs[1].item = null;
    legs[1].id = b.get(id).legs[1].id;
    try book.expectDone(try b.update(id, &legs));
    try equal(paint, b.get(id).legs[1].item.?);
    // A new leg in its place, on none.
    legs[1].id = fixture.id(3400);
    try book.expectDone(try b.update(id, &legs));
    try expect(b.get(id).legs[1].item == null and b.get(id).legs[3].item == null);
}

test "a refund stays on its item when the memo it had is gone" {
    var b = try worksBook();
    defer b.deinit();
    var legs = [_]book.Leg{ out(fixture.bank_a, 100), book.item(in(fixture.market, 100), "Lata") };
    legs[1].item = paint;
    const spec = try b.draft(d(2027, 1, 5), &legs);
    try book.expectDone(try b.create(spec));
    try book.expectDone(try b.reverse(spec.id, &.{}, &.{.{ .item = "Lata", .amount = .of(10), .day = d(2027, 2, 1) }}));
    legs[1].memo = "Balde";
    try book.expectDone(try b.update(spec.id, &legs));
    try equal(paint, b.get(spec.id).legs[2].item.?);
}

test "the purchase sent as a whole keeps the items of its installments, or takes the one sent" {
    var b = try worksBook();
    defer b.deinit();
    const id = try b.buy(300, .{ .total = 3 }, d(2027, 1, 5));
    var whole = [_]book.Leg{ out(fixture.card, 300), in(fixture.market, 300) };
    whole[1].item = paint;
    try book.expectDone(try b.update(id, &whole));
    for (b.get(id).legs) |leg| try expect((leg.item != null) == (leg.direction == .incoming));
    whole[1].item = null;
    try book.expectDone(try b.update(id, &whole));
    try equal(paint, b.get(id).legs[5].item.?);
    whole[1].account = fixture.rent;
    try book.expectDone(try b.update(id, &whole));
    try expect(b.get(id).legs[5].item == null);
}

test "an archived project refuses what changes the entries on it, or takes its items" {
    var b = try worksBook();
    defer b.deinit();
    const id = try b.buy(300, .{ .total = 3 }, d(2027, 1, 5));
    const other = try b.pay(50, d(2027, 1, 6));
    var whole = [_]book.Leg{ out(fixture.card, 300), in(fixture.market, 300) };
    whole[1].item = paint;
    try book.expectDone(try b.update(id, &whole));
    const store = &b.ledger.projects;
    try store.putItem((try items.create(&b.ledger, b.scratch(), .{ .id = gone, .project = party, .account = fixture.rent, .description = "Bolo", .expected = .of(5) })).done);
    try store.archive(projects.archive(store, works, d(2027, 2, 1)).done);
    try book.expectKey("project.archived", try b.update(id, &whole));
    try book.expectKey("project.archived", try b.resend(id, 1, 50));
    try book.expectKey("project.archived", try b.reverse(id, &.{.{ .installment = 1, .day = d(2027, 2, 1) }}, &.{}));
    var legs = [_]book.Leg{ out(fixture.bank_a, 50), in(fixture.market, 50) };
    legs[1].item = paint;
    try book.expectKey("project.archived", try b.update(other, &legs));

    const removal = @import("domain/ledger.zig").chart.removal;
    try equalText("project.archived", removal.delete(&b.ledger, .{ .account = fixture.housing, .rebase = fixture.games }).refused.key);
    try store.archive(projects.reopen(store, works).done);
    try expect(removal.delete(&b.ledger, .{ .account = fixture.housing, .rebase = fixture.games }) == .done);
}

test "a name typed in parts is written composed, and is the same as the composed one" {
    var b = try worksBook();
    defer b.deinit();
    const a = b.scratch();
    const store = &b.ledger.projects;
    try store.putGroup((try projects.saveGroup(store, a, events, "Cafe\u{301}")).done);
    try equalText("Café", store.groups.get(events).?.name);
    try store.putProject((try projects.save(store, a, gone, "Ac\u{327}a\u{303}o")).done);
    try equalText("Ação", store.projects.get(gone).?.name);
    try equalText("project.name.repeated", (try projects.save(store, a, works, "Ação")).refused.key);
}
