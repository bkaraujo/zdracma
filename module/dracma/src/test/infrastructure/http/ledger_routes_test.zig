const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const apis = @import("api.zig");
const Api = apis.Api;
const Status = @import("commons/protocol/http/status.zig").Status;
const wire = @import("infrastructure/http/wire/ledger_wire.zig");

fn token(api: *Api, user: [16]u8) ![]const u8 {
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const opened = try api.open.open(.of(user, .{ .login = "x", .name = "X" }, sessions.nowMs(api.open.io)));
    return api.allocator().dupe(u8, &opened);
}

fn group(name: []const u8) wire.Payload {
    return .{ .change = .{ .group_saved = .{ .id = @splat(40), .name = name } } };
}

fn status(expected: Status, response: anytype) !void {
    try equal(expected, (try response).status);
}

fn refusedWith(api: *Api, expected: Status, key: []const u8, response: anytype) !void {
    const answered = try response;
    try equal(expected, answered.status);

    const refusals = @import("infrastructure/http/wire/access_wire.zig");
    try equalText(key, (try api.decoded(refusals.Refused, answered)).key);
}

test "a ledger is read whole with its version, and a change keeps only on the version it was made on" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const state_path = try api.route("/ledgers/{s}/state", memory.casa);
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);

    const first = try api.decoded(wire.State, try api.call(.get, state_path, bruno, ""));
    try equal(@as(u64, 0), first.version);
    try expect(first.payloads[0].change.? == .ledger_created);

    const change = try api.encoded(wire.Change{ .version = 0, .payloads = &.{group("Casa")} });
    const kept = try api.decoded(wire.Kept, try api.call(.post, changes, bruno, change));
    try equal(@as(u64, 1), kept.version);
    try refusedWith(&api, .conflict, "ledger.changed", api.call(.post, changes, bruno, change));
    // Also when the rules would refuse it on the ledger as it is now.
    const stale = try api.encoded(wire.Change{ .version = 0, .payloads = &.{group(" ")} });
    try refusedWith(&api, .conflict, "ledger.changed", api.call(.post, changes, bruno, stale));

    const second = try api.decoded(wire.State, try api.call(.get, state_path, bruno, ""));
    try equal(@as(u64, 1), second.version);
    var found = false;
    for (second.payloads) |payload| {
        if (payload.change.? == .group_saved) found = std.mem.eql(u8, payload.change.?.group_saved.name, "Casa");
    }
    try expect(found);
}

test "the sequence of an account is the server's, whatever the client sends" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const state_path = try api.route("/ledgers/{s}/state", memory.casa);
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);
    const before = try api.decoded(wire.State, try api.call(.get, state_path, bruno, ""));
    var parent: wire.Account = undefined;
    var greatest: u32 = 0;
    for (before.payloads) |payload| {
        const account = if (payload.change.? == .account_created) payload.change.?.account_created else continue;
        greatest = @max(greatest, account.sequence);
        if (account.parent == null) parent = account;
    }
    for ([_][16]u8{ @splat(70), @splat(71) }, [_][]const u8{ "Uma", "Outra" }, 0..) |id, name, version| {
        const account: wire.Account = .{ .id = id, .sequence = std.math.maxInt(u32), .parent = parent.id, .name = name, .type = parent.type };
        const sent = try api.encoded(wire.Change{ .version = version, .payloads = &.{.{ .change = .{ .account_created = account } }} });
        try status(.ok, api.call(.post, changes, bruno, sent));
    }
    const after = try api.decoded(wire.State, try api.call(.get, state_path, bruno, ""));
    var seen: u32 = 0;
    for (after.payloads) |payload| {
        if (payload.change.? == .account_created) seen = @max(seen, payload.change.?.account_created.sequence);
    }
    try equal(greatest + 2, seen);
}

test "a change that is no change, or comes broken, is refused before it touches the ledger" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const changes = try api.route("/ledgers/{s}/changes", memory.casa);

    try status(.bad_request, api.call(.post, changes, bruno, "\xff"));
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, changes, bruno, ""));
    const created = wire.Payload{ .change = .{ .ledger_created = .{ .roots = &.{ @splat(1), @splat(2), @splat(3), @splat(4), @splat(5) } } } };
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, changes, bruno, try api.encoded(wire.Change{ .payloads = &.{created} })));
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, changes, bruno, try api.encoded(wire.Change{ .payloads = &.{.{}} })));
    const far = wire.Payload{ .change = .{ .ledger_closed = .{ .period = .{ .year = 10_000, .month = 1 } } } };
    try refusedWith(&api, .unprocessable_content, "ledger.change.invalid", api.call(.post, changes, bruno, try api.encoded(wire.Change{ .payloads = &.{far} })));
    try equal(@as(u64, 0), api.memory.version);
}

test "a change of too many payloads, or of too many names, is refused before the ledger is read" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const path = try api.route("/ledgers/{s}/changes", memory.casa);

    const routes = @import("infrastructure/http/server/ledger_routes.zig");
    const many = try api.allocator().alloc(wire.Payload, routes.payloads_max + 1);
    @memset(many, .{ .change = .{ .transaction_deleted = .{ .id = @splat(7) } } });
    try refusedWith(&api, .unprocessable_content, "ledger.change.too_many", api.call(.post, path, bruno, try api.encoded(wire.Change{ .payloads = many })));
    // As many as an import may bring: what refuses it is the transaction that is not there.
    const most = try api.encoded(wire.Change{ .payloads = many[1..] });
    try refusedWith(&api, .unprocessable_content, "transaction.not_found", api.call(.post, path, bruno, most));

    const named = many[0 .. routes.names_max + 1];
    @memset(named, group("Casa"));
    try refusedWith(&api, .unprocessable_content, "ledger.change.too_many", api.call(.post, path, bruno, try api.encoded(wire.Change{ .payloads = named })));
    try equal(@as(u64, 0), api.memory.version);
    try status(.ok, api.call(.post, path, bruno, try api.encoded(wire.Change{ .payloads = named[1..] })));
}

test "a reader reads the ledger and cannot change it; no one outside it sees it" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const ana = try token(&api, memory.ana);
    const change = try api.encoded(wire.Change{ .payloads = &.{group("Casa")} });

    try status(.ok, api.call(.get, try api.route("/ledgers/{s}/state", memory.casa), ana, ""));
    try status(.forbidden, api.call(.post, try api.route("/ledgers/{s}/changes", memory.casa), ana, change));
    try status(.not_found, api.call(.get, try api.route("/ledgers/{s}/state", @splat(9)), ana, ""));

    const guards = @import("infrastructure/http/server/guard.zig");
    const outsider: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = .of(memory.ana, .{ .login = "ana", .name = "Ana" }, 0), .token = "" };
    const reader: guards.Ticket = .{ .actor = .{ .user = memory.ana, .ledger = memory.casa, .role = .reader }, .session = outsider.session, .token = "" };
    try status(.not_found, api.bypass(.get, try api.route("/ledgers/{s}/state", memory.casa), &outsider, ""));
    try status(.forbidden, api.bypass(.post, try api.route("/ledgers/{s}/changes", memory.casa), &reader, change));
    try status(.unauthorized, api.bypass(.get, try api.route("/ledgers/{s}/state", memory.casa), null, ""));
    try status(.unauthorized, api.bypass(.post, try api.route("/ledgers/{s}/changes", memory.casa), null, change));
    try status(.not_found, api.bypass(.get, guards.prefix ++ "/ledgers/x/state", &reader, ""));
    try status(.not_found, api.bypass(.post, guards.prefix ++ "/ledgers/x/changes", &reader, change));
}

test "what the storage fails goes up, and nothing is kept" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const change = try api.encoded(wire.Change{ .payloads = &.{group("Casa")} });
    api.memory.load_fails = error.NoDatabase;
    try status(.internal_server_error, api.call(.get, try api.route("/ledgers/{s}/state", memory.casa), bruno, ""));
    try status(.internal_server_error, api.call(.post, try api.route("/ledgers/{s}/changes", memory.casa), bruno, change));
    api.memory.load_fails = null;
    api.memory.keep_fails = error.NoDatabase;
    try status(.internal_server_error, api.call(.post, try api.route("/ledgers/{s}/changes", memory.casa), bruno, change));
    try equal(@as(u64, 0), api.memory.version);
    try equal(api.memory.rollbacks, 3);
    api.memory.keep_fails = null;
    api.memory.commit_fails = error.ConnectionLost;
    try status(.service_unavailable, api.call(.get, try api.route("/ledgers/{s}/state", memory.casa), bruno, ""));
    try status(.service_unavailable, api.call(.post, try api.route("/ledgers/{s}/changes", memory.casa), bruno, change));
    try equal(api.memory.commits, 0);
    try equal(api.memory.rollbacks, 5);
    // The connection gone, the rollback fails too: the answer is the same.
    api.memory.rollback_fails = error.ConnectionLost;
    try status(.service_unavailable, api.call(.get, try api.route("/ledgers/{s}/state", memory.casa), bruno, ""));
}

test "out of memory at any point of a change, the request fails and nothing is kept" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const bruno = try token(&api, memory.bruno);
    const path = try api.route("/ledgers/{s}/changes", memory.casa);
    const leg: wire.Leg = .{ .id = @splat(50), .account = @splat(11), .amount = 10 };
    const transaction: wire.Transaction = .{ .id = @splat(51), .date = 20_000, .legs = &.{ leg, leg } };
    const change = try api.encoded(wire.Change{ .payloads = &.{ group("Casa"), .{ .change = .{ .transaction_held = transaction } } } });
    for (0..400) |fail| {
        var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
        defer arena.deinit();
        var failing: std.testing.FailingAllocator = .init(arena.allocator(), .{ .fail_index = fail });
        _ = api.callIn(failing.allocator(), .post, path, bruno, change) catch {};
    }
    try equal(@as(u64, 0), api.memory.version);
}
