const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const Status = @import("commons/protocol/http/status.zig").Status;
const ids = @import("domain/shared/id.zig");
const wire = @import("infrastructure/http/wire/entry_wire.zig");
const screen_wire = @import("infrastructure/http/wire/screen_wire.zig");
const fixture = @import("screens_fixture.zig");

const sofa: ids.Id = @splat(61);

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

fn refusedWith(api: *Api, expected: Status, key: []const u8, response: anytype) !void {
    const answered = try response;
    try equal(expected, answered.status);

    const refusals = @import("infrastructure/http/wire/access_wire.zig");
    try equalText(key, (try api.decoded(refusals.Refused, answered)).key);
}

fn pathOf(api: *Api, id: ids.Id, rest: []const u8) ![]const u8 {
    var buffer: [36]u8 = undefined;
    const head = try api.route("/ledgers/{s}/transactions/", memory.casa);
    return std.mem.concat(api.allocator(), u8, &.{ head, ids.text(id, &buffer), rest });
}

/// The transaction of the line `name` of December 2026, of all the accounts that have one.
fn named(api: *Api, bruno: []const u8, name: []const u8) !ids.Id {
    var query: std.ArrayList(u8) = .empty;
    try query.appendSlice(api.allocator(), try api.route("/ledgers/{s}/statement?year=2026&month=12&accounts=", memory.casa));
    for ([_]ids.Id{ fixture.nubank, fixture.carteira, fixture.btg, fixture.xp }) |id| {
        var buffer: [36]u8 = undefined;
        try query.print(api.allocator(), "{s},", .{ids.text(id, &buffer)});
    }

    const found = try api.decoded(screen_wire.Statement, try api.call(.get, query.items, bruno, ""));
    for (found.lines) |line| {
        if (std.mem.eql(u8, line.name, name)) return line.transaction;
    }
    return error.NotFound;
}

fn read(api: *Api, bruno: []const u8, id: ids.Id) !wire.Entry {
    const answered = try api.call(.get, try pathOf(api, id, ""), bruno, "");
    try equal(Status.ok, answered.status);
    return api.decoded(wire.Entry, answered);
}

/// What Salvar sends when nothing was changed.
fn unchanged(api: *Api, entry: wire.Entry) !wire.EntryEdit {
    const rows = try api.allocator().alloc(wire.EditLine, entry.lines.len);
    for (rows, entry.lines, 0..) |*slot, line, index| slot.* = .{
        .source = @intCast(index),
        .from = line.from,
        .to = line.to,
        .day = line.day,
        .installment = line.installment,
        .memo = line.memo,
        .item = line.item,
        .cents = line.cents,
    };
    return .{ .version = entry.version, .title = entry.title, .note = entry.note, .realized = entry.realized, .lines = rows };
}

fn save(api: *Api, bruno: []const u8, id: ids.Id, edit: wire.EntryEdit) !@import("commons/protocol/http/message.zig").Response {
    return api.call(.put, try pathOf(api, id, ""), bruno, try api.encoded(edit));
}

fn undo(api: *Api, bruno: []const u8, id: ids.Id, asked: wire.EntryReversal) !@import("commons/protocol/http/message.zig").Response {
    return api.call(.post, try pathOf(api, id, "/reversals"), bruno, try api.encoded(asked));
}

test "the drawer: the lines, years and choices of an entry come ready; Salvar writes it whole" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const id = try named(&api, bruno, "Notebook");
    const entry = try read(&api, bruno, id);
    try equalText("Notebook", entry.title);
    try equal(@as(i64, 300_000), entry.value);
    try equal(@as(u32, 10), entry.installments);
    try equal(@as(usize, 10), entry.lines.len);
    try equalText("Cartão BTG", entry.lines[0].from_name);
    try equalText("Mercado", entry.lines[0].to_name);
    try equalText("—", entry.lines[0].item_name);
    try expect(entry.lines[0].reversible and !entry.lines[0].locked);
    try equal(@as(usize, 2), entry.years.len);
    try equal(wire.EntryYear{ .year = 2026, .count = 2, .cents = 60_000 }, entry.years[0]);
    try equal(@as(usize, 0), entry.undoings.len);
    try equal(@as(usize, 13), entry.accounts.len);
    try equal(@as(usize, 2), entry.items.len);
    try equalText("Reforma da cozinha · Armário", entry.items[0].name);

    var edit = try unchanged(&api, entry);
    edit.title = " Notebook novo ";
    edit.note = "Garantia de um ano";
    try equal(Status.ok, (try save(&api, bruno, id, edit)).status);
    const kept = try read(&api, bruno, id);
    try equalText("Notebook novo", kept.title);
    try equalText("Garantia de um ano", kept.note);
    try equal(entry.day, kept.day);

    const paint = try named(&api, bruno, "Tinta");
    const one = try read(&api, bruno, paint);
    try equalText("Reforma da cozinha · Pintura", one.lines[0].item_name);
    var moved = try unchanged(&api, one);
    const rows = try api.allocator().dupe(wire.EditLine, moved.lines);
    rows[0].day = fixture.day(2026, 12, 9);
    rows[0].memo = " lata ";
    moved.lines = try std.mem.concat(api.allocator(), wire.EditLine, &.{ rows, &.{.{ .from = fixture.xp, .to = fixture.aluguel, .day = rows[0].day, .cents = 500 }} });
    try equal(Status.ok, (try save(&api, bruno, paint, moved)).status);
    const split = try read(&api, bruno, paint);
    try equal(@as(usize, 2), split.lines.len);
    try equal(@as(i64, 30_500), split.value);
    try equal(fixture.day(2026, 12, 9), split.day);
    try equalText("lata", split.lines[0].memo);
}

test "the drawer: what is refused is said; a change over another version is a conflict" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const id = try named(&api, bruno, "Tinta");
    const entry = try read(&api, bruno, id);
    const edit = try unchanged(&api, entry);
    const rows = try api.allocator().dupe(wire.EditLine, edit.lines);
    var wrong = edit;
    wrong.lines = rows;
    rows[0].from = null;
    try refusedWith(&api, .unprocessable_content, "entry.ui.legs.sides", save(&api, bruno, id, wrong));
    rows[0] = edit.lines[0];
    rows[0].to = null;
    try refusedWith(&api, .unprocessable_content, "entry.ui.legs.sides", save(&api, bruno, id, wrong));
    rows[0] = edit.lines[0];
    rows[0].cents = 0;
    try refusedWith(&api, .unprocessable_content, "entry.ui.legs.value", save(&api, bruno, id, wrong));
    rows[0] = edit.lines[0];
    rows[0].day = 9_000_000;
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", save(&api, bruno, id, wrong));
    rows[0] = edit.lines[0];
    rows[0].installment = 70_000;
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", save(&api, bruno, id, wrong));

    try equal(Status.unauthorized, (try api.bypass(.get, try pathOf(&api, id, ""), null, "")).status);
    var lost = edit;
    const extra = try api.allocator().dupe(wire.EditLine, edit.lines);
    extra[0].source = 99;
    extra[0].item = null;
    lost.lines = extra;
    try equal(Status.ok, (try save(&api, bruno, id, lost)).status);
    const archived = try api.route("/ledgers/{s}/projects/", memory.casa);
    var buffer: [36]u8 = undefined;
    const kitchen = try std.mem.concat(api.allocator(), u8, &.{ archived, ids.text(fixture.cozinha, &buffer), "/archived" });
    try equal(Status.ok, (try api.call(.put, kitchen, bruno, try api.encoded(screen_wire.Archive{ .archived = true, .day = entry.day }))).status);
    try equal(@as(usize, 0), (try read(&api, bruno, id)).items.len);

    var old = edit;
    old.version = api.memory.version - 1;
    try refusedWith(&api, .conflict, "ledger.changed", save(&api, bruno, id, old));
    try refusedWith(&api, .conflict, "ledger.changed", undo(&api, bruno, id, .{ .version = old.version, .day = entry.day }));
    var current = edit;
    current.version = api.memory.version;
    try refusedWith(&api, .not_found, "transaction.not_found", save(&api, bruno, @splat(99), current));
    try refusedWith(&api, .not_found, "transaction.not_found", undo(&api, bruno, @splat(99), .{ .version = current.version }));
    try equal(Status.bad_request, (try api.call(.put, try pathOf(&api, id, ""), bruno, "\xff")).status);
    try equal(Status.bad_request, (try api.call(.post, try pathOf(&api, id, "/reversals"), bruno, "\xff")).status);
    try equal(Status.not_found, (try api.call(.get, try pathOf(&api, @splat(99), ""), bruno, "")).status);
    const head = try api.route("/ledgers/{s}/transactions/x", memory.casa);
    try equal(Status.not_found, (try api.call(.get, head, bruno, "")).status);
    try equal(Status.not_found, (try api.call(.put, head, bruno, "")).status);
    try equal(Status.not_found, (try api.call(.post, try std.mem.concat(api.allocator(), u8, &.{ head, "/reversals" }), bruno, "")).status);
    const ana = try token(&api, memory.ana);
    try equal(Status.forbidden, (try save(&api, ana, id, edit)).status);
}

test "the drawer: Estornar an installment and take it back; a line of a closed month stays as it was" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const id = try named(&api, bruno, "Notebook");
    var entry = try read(&api, bruno, id);
    const today = fixture.day(2026, 12, 20);
    try equal(Status.ok, (try undo(&api, bruno, id, .{ .version = entry.version, .number = 2, .day = today })).status);
    entry = try read(&api, bruno, id);
    try equal(@as(usize, 1), entry.undoings.len);
    try expect(!entry.undoings[0].refund);
    try expect(!entry.lines[1].reversible);
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", undo(&api, bruno, id, .{ .version = entry.version, .undo = true, .number = 1 }));
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", undo(&api, bruno, id, .{ .version = entry.version, .number = 70_000, .day = today }));
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", undo(&api, bruno, id, .{ .version = entry.version, .number = 3, .day = 9_000_000 }));
    try equal(Status.ok, (try undo(&api, bruno, id, .{ .version = entry.version, .undo = true })).status);
    entry = try read(&api, bruno, id);
    try equal(@as(usize, 0), entry.undoings.len);

    const ledger_wire = @import("infrastructure/http/wire/ledger_wire.zig");
    const close = [_]ledger_wire.Payload{.{ .change = .{ .ledger_closed = .{ .period = .{ .year = 2026, .month = 11 } } } }};
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);
    const closed = try api.call(.post, changes, bruno, try api.encoded(ledger_wire.Change{ .version = api.memory.version, .payloads = &close }));
    try equal(Status.ok, closed.status);
    entry = try read(&api, bruno, id);
    try expect(entry.lines[0].locked and !entry.lines[1].locked);
    var edit = try unchanged(&api, entry);
    const rows = try api.allocator().dupe(wire.EditLine, edit.lines);
    rows[0].cents = 1;
    edit.lines = rows;
    try equal(Status.ok, (try save(&api, bruno, id, edit)).status);
    try equal(@as(i64, 30_000), (try read(&api, bruno, id)).lines[0].cents);
}

test "out of memory at any point of the drawer, the request fails and nothing is kept" {
    var api: Api = undefined;
    const bruno = try seeded(&api);
    defer api.deinit();
    const id = try named(&api, bruno, "Tinta");
    const entry = try read(&api, bruno, id);
    const version = api.memory.version;
    var stale = try unchanged(&api, entry);
    stale.version += 1;
    const body = try api.encoded(stale);
    const reversal = try api.encoded(wire.EntryReversal{ .version = version + 1, .day = entry.day });
    const Method = @import("commons/protocol/http/method.zig").Method;
    const asked = [_]struct { Method, []const u8, []const u8 }{
        .{ .get, try pathOf(&api, id, ""), "" },
        .{ .put, try pathOf(&api, id, ""), body },
        .{ .post, try pathOf(&api, id, "/reversals"), reversal },
    };
    for (asked) |each| {
        for (0..600) |fail| {
            var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
            defer arena.deinit();
            var failing: std.testing.FailingAllocator = .init(arena.allocator(), .{ .fail_index = fail });
            _ = api.callIn(failing.allocator(), each[0], each[1], bruno, each[2]) catch {};
        }
    }
    try equal(version, api.memory.version);
}
