// The rules a change must keep to be applied, as the server checks what a client sends.
const std = @import("std");
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const validation = @import("domain/replication/validation.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const samples = @import("infrastructure/ui/shell/sample.zig");

const today: @import("commons/time.zig").date.Date = .{ .year = 2026, .month = 12, .day = 15 };

fn key(outcome: @import("domain/shared.zig").refusal.Outcome(events.Payload)) []const u8 {
    return switch (outcome) {
        .done => "",
        .refused => |found| found.key,
    };
}

/// The example ledger, in a book of `dir`.
fn example(dir: std.Io.Dir, scratch: std.mem.Allocator) !books.Book {
    var book: books.Book = try .open(gpa, io, dir, scratch, @splat(1), @splat(2));
    errdefer book.close();
    try samples.fill(&book, scratch, today);
    return book;
}

test "every thing of the example ledger keeps the rules when the ledger is made again one by one" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    var book = try example(tmp.dir, scratch);
    defer book.close();

    const snapshot = @import("domain/replication/snapshot.zig");
    const payloads = try snapshot.state(scratch, &book.replica);
    var again: replicas.Replica = try .init(gpa, book.replica.ledger.id, payloads[0].ledger_created.roots);
    defer again.deinit();
    // The archivings after the transactions they froze, and the closing last: as they were made.
    var later: std.ArrayList(events.Payload) = .empty;
    var ordered: std.ArrayList(events.Payload) = .empty;
    for (payloads[1..]) |payload| {
        switch (payload) {
            .account_deleted, .transaction_deleted, .conflict_discarded, .transaction_held => {},
            .account_created => |account| if (account.parent != null) try ordered.append(scratch, payload),
            .project_archived, .ledger_closed => try later.append(scratch, payload),
            else => try ordered.append(scratch, payload),
        }
    }
    try ordered.appendSlice(scratch, later.items);
    const reduce = @import("domain/replication/reduce.zig");
    for (ordered.items, 1..) |payload, at| {
        const refused = key(try validation.check(&again, scratch, payload));
        if (refused.len > 0) {
            std.debug.print("{t} refused: {s}\n", .{ payload, refused });
            return error.TestUnexpectedResult;
        }
        const header: events.Header = .{ .id = @splat(@intCast(at % 256)), .ledger = again.ledger.id, .device = @splat(3), .hlc = @bitCast(@as(u64, at) << 16) };
        var event_id = header;
        std.mem.writeInt(u64, event_id.id[0..8], at, .little);
        _ = try reduce.receive(&again, scratch, .{ .header = event_id, .payload = payload });
    }
    try std.testing.expectEqual(book.ledger().transactions.all().len, again.ledger.transactions.all().len);
}

test "what breaks the rules of the domain is refused, as the screens would refuse it" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    var book = try example(tmp.dir, scratch);
    defer book.close();
    const replica = &book.replica;
    const ledger = book.ledger();
    const chart = &ledger.chart;
    const expense = samples.rootOf(chart, .expense);
    const unknown: [16]u8 = @splat(0xEE);

    const check = struct {
        fn of(on: *const replicas.Replica, a: std.mem.Allocator, payload: events.Payload) ![]const u8 {
            return key(try validation.check(on, a, payload));
        }
    }.of;

    try equalText("ledger.change.invalid", try check(replica, scratch, .{ .ledger_created = .{ .roots = @splat(@splat(1)) } }));
    const any = ledger.transactions.all()[0];
    try equalText("ledger.change.invalid", try check(replica, scratch, .{ .transaction_held = any }));

    // Accounts.
    const existing = chart.get(expense).*;
    try equalText("account.exists", try check(replica, scratch, .{ .account_created = existing }));
    try equalText("account.name.min_length", try check(replica, scratch, .{ .account_created = .{ .id = unknown, .parent = expense, .name = "x", .type = .expense } }));
    try equalText("", try check(replica, scratch, .{ .account_created = .{ .id = unknown, .parent = expense, .name = "Pets", .type = .expense } }));
    try equalText("account.not_found", try check(replica, scratch, .{ .account_changed = .{ .id = unknown, .parent = expense, .name = "Pets", .type = .expense } }));
    try equalText("account.root.not_inactivable", try check(replica, scratch, .{ .account_frozen = .{ .id = expense, .inactive = true } }));
    try expect((try check(replica, scratch, .{ .account_deleted = .{ .account = expense } })).len > 0);

    const card: @import("domain/ledger.zig").chart.Account = .{ .id = unknown, .parent = expense, .name = "Pets", .type = .expense };
    for ([_][2]?u8{ .{ 0, 5 }, .{ 32, 5 }, .{ 5, 0 }, .{ null, 32 } }) |days| {
        var wrong = card;
        wrong.closing_day, wrong.due_day = days;
        try equalText("ledger.change.invalid", try check(replica, scratch, .{ .account_created = wrong }));
        try equalText("ledger.change.invalid", try check(replica, scratch, .{ .account_changed = wrong }));
    }
    for ([_]u8{ 0, 13 }) |month| {
        const planned: events.Payload = .{ .budget_saved = .{ .year = 2026, .items = &.{.{ .account = expense, .month = month, .amount = .of(100) }} } };
        try equalText("ledger.change.invalid", try check(replica, scratch, planned));
    }

    // Transactions.
    const bank = for (chart.accounts.values()) |account| {
        if (account.type == .bank and account.parent != null) break account.id;
    } else unreachable;

    const model = @import("domain/ledger.zig").transaction;
    const Money = @import("domain/shared.zig").money.Money;
    const outgoing: model.Leg = .{ .id = @splat(0x51), .account = bank, .direction = .outgoing, .amount = Money.of(1000) };
    const incoming: model.Leg = .{ .id = @splat(0x52), .account = expense, .direction = .incoming, .amount = Money.of(1000) };
    const fine: model.Transaction = .{ .id = @splat(0x50), .description = "Mercado", .date = today, .legs = &.{ outgoing, incoming } };
    try equalText("", try check(replica, scratch, .{ .transaction_written = fine }));
    var broken = fine;
    broken.description = null;
    try equalText("transaction.description.required", try check(replica, scratch, .{ .transaction_written = broken }));
    broken = fine;
    broken.description = &(@as([81]u8, @splat('d')));
    try equalText("transaction.description.too_long", try check(replica, scratch, .{ .transaction_written = broken }));
    broken = fine;
    broken.legs = &.{outgoing};
    try equalText("transaction.splits.min", try check(replica, scratch, .{ .transaction_written = broken }));
    var stray = incoming;
    stray.account = unknown;
    broken.legs = &.{ outgoing, stray };
    try equalText("account.not_found", try check(replica, scratch, .{ .transaction_written = broken }));
    var zero = incoming;
    zero.amount = Money.of(0);
    broken.legs = &.{ outgoing, zero };
    try equalText("transaction.split.not_positive", try check(replica, scratch, .{ .transaction_written = broken }));
    var lost = incoming;
    lost.item = unknown;
    broken.legs = &.{ outgoing, lost };
    try equalText("project.item.not_found", try check(replica, scratch, .{ .transaction_written = broken }));
    var short = incoming;
    short.memo = "x";
    broken.legs = &.{ outgoing, short };
    try equalText("transaction.split.memo_too_short", try check(replica, scratch, .{ .transaction_written = broken }));
    var more = incoming;
    more.amount = Money.of(999);
    broken.legs = &.{ outgoing, more };
    try equalText("transaction.balance.sum", try check(replica, scratch, .{ .transaction_written = broken }));

    broken = fine;
    broken.date = .{ .year = 9999, .month = 12, .day = 1 };
    var parcels = [_]model.Leg{ outgoing, incoming };
    for (&parcels) |*parcel| parcel.installment = 2;
    broken.legs = &parcels;
    try equalText("transaction.date.range", try check(replica, scratch, .{ .transaction_written = broken }));

    // An item of the archived project, and a transaction already on one.
    var archived_item: ?@import("domain/projects.zig").store.Item = null;
    for (ledger.projects.items.values()) |item| {
        if (ledger.projects.isArchived(item.project)) archived_item = item;
    }
    var on_item = incoming;
    on_item.item = archived_item.?.id;
    on_item.account = archived_item.?.account;
    broken.legs = &.{ outgoing, on_item };
    try equalText("project.archived", try check(replica, scratch, .{ .transaction_written = broken }));
    for (ledger.transactions.all()) |stored| {
        if (!ledger.projects.touchesArchived(stored)) continue;
        var touched = stored;
        touched.legs = &.{ outgoing, incoming };
        try equalText("project.archived", try check(replica, scratch, .{ .transaction_written = touched }));
        break;
    }
    var changed = any;
    changed.description = "Outra";
    _ = try check(replica, scratch, .{ .transaction_written = changed });
    try equalText("transaction.not_found", try check(replica, scratch, .{ .transaction_deleted = .{ .id = unknown } }));
    try equalText("", try check(replica, scratch, .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 1 } } }));

    try equalText("ledger.period.range", try check(replica, scratch, .{ .ledger_closed = .{ .period = .{ .year = 10000, .month = 1 } } }));

    // Budgets, projects, groups, items and rules.
    try equalText("budget.year.range", try check(replica, scratch, .{ .budget_saved = .{ .year = 1, .items = &.{} } }));
    try equalText("project.name.required", try check(replica, scratch, .{ .project_saved = .{ .id = unknown, .name = " " } }));
    try equalText("project.group.not_found", try check(replica, scratch, .{ .project_saved = .{ .id = unknown, .name = "Novo", .group = unknown } }));
    const group = ledger.projects.groups.keys()[0];
    try equalText("", try check(replica, scratch, .{ .project_saved = .{ .id = unknown, .name = "Novo", .group = group } }));
    try equalText("", try check(replica, scratch, .{ .project_saved = .{ .id = unknown, .name = "Novo" } }));
    try equalText("project.not_found", try check(replica, scratch, .{ .project_deleted = .{ .id = unknown } }));
    try equalText("project.not_found", try check(replica, scratch, .{ .project_archived = .{ .project = unknown, .on = today } }));
    try equalText("project.not_found", try check(replica, scratch, .{ .project_archived = .{ .project = unknown, .on = null } }));
    try equalText("project.group.name.required", try check(replica, scratch, .{ .group_saved = .{ .id = unknown, .name = "" } }));
    try equalText("project.group.not_found", try check(replica, scratch, .{ .group_deleted = .{ .id = unknown } }));
    var item = archived_item.?;
    try equalText("project.archived", try check(replica, scratch, .{ .item_saved = item }));
    item.project = unknown;
    try equalText("project.item.project.fixed", try check(replica, scratch, .{ .item_saved = item }));
    item.id = unknown;
    try equalText("project.not_found", try check(replica, scratch, .{ .item_saved = item }));
    try equalText("project.item.not_found", try check(replica, scratch, .{ .item_deleted = .{ .id = unknown } }));
    try equalText("rule.prefix.too_short", try check(replica, scratch, .{ .rule_saved = .{ .id = unknown, .prefix = "AB", .category = expense } }));
    try equalText("rule.not_found", try check(replica, scratch, .{ .rule_deleted = .{ .id = unknown } }));
    try equalText("rule.empty", try check(replica, scratch, .{ .rule_saved = .{ .id = unknown, .prefix = "ABC" } }));
    try equalText("", try check(replica, scratch, .{ .rule_saved = .{ .id = unknown, .prefix = "ABC", .note = "Conferir" } }));
}

test "a transaction held in the queue of conflicts may be discarded" {
    var replica: replicas.Replica = try .init(gpa, @splat(1), .{ @splat(2), @splat(3), @splat(4), @splat(5), @splat(6) });
    defer replica.deinit();
    try replica.held.put(.{ .id = @splat(9), .date = today, .legs = &.{} });
    try equalText("", key(try validation.check(&replica, gpa, .{ .conflict_discarded = .{ .id = @splat(9) } })));
    try equalText("transaction.not_found", key(try validation.check(&replica, gpa, .{ .conflict_discarded = .{ .id = @splat(8) } })));
    try equalText("transaction.not_found", key(try validation.check(&replica, gpa, .{ .transaction_deleted = .{ .id = @splat(9) } })));
}

test "the server takes the reversal of a purchase paid at once in the month closed" {
    const fixture = @import("../fixture.zig");
    const kits = @import("../book.zig");
    var book: kits.Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, kits.d(2026, 10, 15));
    const reversal = @import("domain/ledger.zig").transaction.reversal;
    const days = [_]reversal.Day{.{ .installment = 0, .day = kits.d(2026, 11, 5) }};
    book.ledger.close(.{ .year = 2026, .month = 10 });
    const reversed = (try reversal.reverse(&book.ledger, book.scratch(), .{ .id = id, .days = &days, .source = book.source() })).done;

    var replica: replicas.Replica = try .init(gpa, fixture.id(1), @splat(@splat(9)));
    defer replica.deinit();
    std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    defer std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    try equalText("", key(try validation.check(&replica, book.scratch(), .{ .transaction_written = reversed })));
    var moved = reversed;
    moved.date = kits.d(2026, 11, 1);
    try equalText("ledger.closed", key(try validation.check(&replica, book.scratch(), .{ .transaction_written = moved })));
}

test "what is sent is written as the rules clean it, and what is stored may be sent back as it is" {
    const fixture = @import("../fixture.zig");
    const kits = @import("../book.zig");
    var book: kits.Book = try .init(gpa);
    defer book.deinit();
    const scratch = book.scratch();
    const old: kits.Id = fixture.id(700);
    var stored_legs = [_]kits.Leg{
        kits.out(fixture.bank_a, 5), kits.item(kits.in(fixture.market, 3), "Cabo"), kits.item(kits.in(fixture.rent, 2), "Fone "),
    };
    for (&stored_legs) |*leg| leg.realized = true;
    try book.ledger.transactions.put(.{ .id = old, .date = today, .name = "ANTIGA ", .legs = &stored_legs });
    try book.ledger.projects.putGroup(.{ .id = fixture.id(701), .name = "Casa" });

    var replica: replicas.Replica = try .init(gpa, fixture.id(1), @splat(@splat(9)));
    defer replica.deinit();
    std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    defer std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);

    const use_case = @import("application/usecases/replication_use_case.zig");
    const legs = [_]kits.Leg{ kits.out(fixture.bank_a, 5), kits.item(kits.in(fixture.market, 5), " Cabo ") };
    const refused = try use_case.change(io, scratch, &replica, @splat(3), &.{
        .{ .account_created = .{ .id = fixture.id(710), .parent = fixture.expense, .name = " Pets ", .type = .expense, .inactive = true } },
        .{ .project_saved = .{ .id = fixture.id(711), .name = " Obra ", .group = fixture.id(701) } },
        .{ .group_saved = .{ .id = fixture.id(712), .name = " Viagens " } },
        .{ .item_saved = .{ .id = fixture.id(713), .project = fixture.id(711), .account = fixture.market, .description = " Tinta ", .expected = .of(9) } },
        .{ .rule_saved = .{ .id = fixture.id(714), .prefix = " ifood ", .category = fixture.market, .uses = 3 } },
        .{ .transaction_written = .{ .id = fixture.id(715), .description = " Compra ", .note = "  ", .date = today, .legs = &legs } },
        .{ .transaction_written = book_old: {
            var sent = replica.ledger.transactions.find(old).?.*;
            sent.description = " Nova ";
            break :book_old sent;
        } },
    });
    try expect(refused == null);
    const ledger = &replica.ledger;
    try equalText("Pets", ledger.chart.get(fixture.id(710)).name);
    try expect(!ledger.chart.get(fixture.id(710)).inactive);
    try equalText("Obra", ledger.projects.projects.get(fixture.id(711)).?.name);
    try std.testing.expectEqual(fixture.id(701), ledger.projects.projects.get(fixture.id(711)).?.group.?);
    try equalText("Viagens", ledger.projects.groups.get(fixture.id(712)).?.name);
    try equalText("Tinta", ledger.projects.items.get(fixture.id(713)).?.description);
    const rule = ledger.rules.map.get(fixture.id(714)).?;
    try equalText("IFOOD", rule.prefix);
    try std.testing.expectEqual(@as(u32, 3), rule.uses);
    const made = ledger.transactions.find(fixture.id(715)).?;
    try equalText("Compra", made.description.?);
    try expect(made.note == null);
    try equalText("Cabo", made.legs[1].memo.?);
    const again = ledger.transactions.find(old).?;
    try equalText("ANTIGA ", again.name.?);
    try equalText("Nova", again.description.?);
    try equalText("Fone ", again.legs[2].memo.?);
}

test "the server refuses what gives back more than was paid, and an installment past the last" {
    const fixture = @import("../fixture.zig");
    const kits = @import("../book.zig");
    var book: kits.Book = try .init(gpa);
    defer book.deinit();
    const id = try book.pay(100, today);
    var replica: replicas.Replica = try .init(gpa, fixture.id(1), @splat(@splat(9)));
    defer replica.deinit();
    std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    defer std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    const scratch = book.scratch();
    var sent = replica.ledger.transactions.find(id).?.*;
    var legs = [_]kits.Leg{ sent.legs[0], kits.item(sent.legs[1], "Fone"), undefined, undefined };
    for (legs[2..], legs[0..2], 0..) |*leg, bought, at| leg.* = bought.refundOf(fixture.id(@intCast(800 + at)), .of(101), today);
    sent.legs = &legs;
    try equalText("transaction.refund.over", key(try validation.check(&replica, scratch, .{ .transaction_written = sent })));
    var new = sent;
    new.id = fixture.id(810);
    try equalText("transaction.refund.over", key(try validation.check(&replica, scratch, .{ .transaction_written = new })));
    // One that does not say the item it gives back is refused too.
    var nameless = legs;
    for (nameless[2..]) |*leg| leg.amount = .of(1);
    for (&nameless) |*leg| leg.memo = null;
    new.legs = &nameless;
    try equalText("transaction.refund.item", key(try validation.check(&replica, scratch, .{ .transaction_written = new })));
    const stored = replica.ledger.transactions.find(id).?.*;
    var old = stored;
    old.legs = &nameless;
    try replica.ledger.transactions.put(old);
    old.note = "Conferir";
    try equalText("", key(try validation.check(&replica, scratch, .{ .transaction_written = old })));

    // One written so before may still change.
    try replica.ledger.transactions.put(sent);
    sent.note = "Conferir";
    try equalText("", key(try validation.check(&replica, scratch, .{ .transaction_written = sent })));

    const parcels = [_]kits.Leg{ kits.numbered(legs[0], 3, null), kits.numbered(legs[1], 3, null) };
    new.legs = &parcels;
    try equalText("transaction.installments.splits", key(try validation.check(&replica, scratch, .{ .transaction_written = new })));
}

test "the server takes a purchase as long as one may be, and refuses more legs or installments than that" {
    const fixture = @import("../fixture.zig");
    const kits = @import("../book.zig");
    var book: kits.Book = try .init(gpa);
    defer book.deinit();
    const id = try book.buy(99_900, .{ .total = 999 }, today);
    var replica: replicas.Replica = try .init(gpa, fixture.id(1), @splat(@splat(9)));
    defer replica.deinit();
    std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);
    defer std.mem.swap(@TypeOf(replica.ledger), &replica.ledger, &book.ledger);

    // Every installment reversed, in memory of the size of the legs and not of its square.
    const scratch = book.scratch();
    var sent = replica.ledger.transactions.find(id).?.*;
    const legs = try scratch.alloc(kits.Leg, 2 * sent.legs.len);
    @memcpy(legs[0..sent.legs.len], sent.legs);
    for (legs[sent.legs.len..], sent.legs, 0..) |*leg, bought, at| {
        leg.* = bought.reversedOn(fixture.id(@intCast(10_000 + at)), sent.effective(bought));
    }
    sent.legs = legs;
    const room = try gpa.alloc(u8, 8 * legs.len * @sizeOf(kits.Leg));
    defer gpa.free(room);
    var fixed: std.heap.FixedBufferAllocator = .init(room);
    try equalText("", key(try validation.check(&replica, fixed.allocator(), .{ .transaction_written = sent })));

    const checks = @import("domain/ledger.zig").transaction.check;
    var crowded = sent;
    const many = try scratch.alloc(kits.Leg, checks.legs_max + 1);
    @memset(many, legs[0]);
    crowded.legs = many;
    try equalText("transaction.splits.max", key(try validation.check(&replica, scratch, .{ .transaction_written = crowded })));
    sent.installments = 1000;
    try equalText("transaction.installments.range", key(try validation.check(&replica, scratch, .{ .transaction_written = sent })));

    // What the database would not take: no installments at all, and a number or a due day the kind of the leg has not.
    sent.installments = 0;
    try equalText("transaction.installments.range", key(try validation.check(&replica, scratch, .{ .transaction_written = sent })));
    sent.installments = 999;
    const paid = legs[0];
    const undone = legs[legs.len - 1];
    var odd = [_]kits.Leg{ paid, paid, undone, undone, undone };
    odd[0].installment = 0;
    odd[1].due = null;
    odd[2].due = null;
    odd[3].kind = .refund;
    odd[4].kind = .refund;
    odd[4].installment = null;
    odd[4].due = null;
    for (odd) |leg| {
        legs[0] = leg;
        try equalText("transaction.installments.splits", key(try validation.check(&replica, scratch, .{ .transaction_written = sent })));
    }
}

test "a change of many payloads takes no more memory than a few, and why it was refused outlives them" {
    const fixture = @import("../fixture.zig");
    const Payload = events.Payload;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const payloads = try arena.allocator().alloc(Payload, 300);
    for (payloads, 0..) |*payload, i| {
        const name = try std.fmt.allocPrint(arena.allocator(), "Grupo {d}", .{i});
        payload.* = .{ .group_saved = .{ .id = fixture.id(@intCast(900 + i)), .name = name } };
    }
    var replica: replicas.Replica = try .init(gpa, fixture.id(1), @splat(@splat(9)));
    defer replica.deinit();

    const use_case = @import("application/usecases/replication_use_case.zig");
    // What is given back is counted too: each name compared with all the others would pass 1 MiB.
    var counted: std.testing.FailingAllocator = .init(gpa, .{});
    try expect(try use_case.change(io, counted.allocator(), &replica, @splat(3), payloads) == null);
    try std.testing.expectEqual(300, replica.ledger.projects.groups.count());
    try equalText("Grupo 299", replica.ledger.projects.groups.get(fixture.id(900 + 299)).?.name);
    try expect(counted.allocated_bytes < 256 * 1024);

    const again: Payload = .{ .group_saved = .{ .id = fixture.id(899), .name = " Grupo 7 " } };
    const refused = (try use_case.change(io, gpa, &replica, @splat(3), &.{again})).?;
    defer gpa.free(refused.params[0].text);
    try equalText("project.group.name.repeated", refused.key);
    try equalText("Grupo 7", refused.params[0].text);
    const gone: Payload = .{ .group_deleted = .{ .id = fixture.id(1) } };
    try equalText("project.group.not_found", (try use_case.change(io, gpa, &replica, @splat(3), &.{gone})).?.key);
}
