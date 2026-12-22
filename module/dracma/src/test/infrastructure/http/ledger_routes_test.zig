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

    const second = try api.decoded(wire.State, try api.call(.get, state_path, bruno, ""));
    try equal(@as(u64, 1), second.version);
    var found = false;
    for (second.payloads) |payload| {
        if (payload.change.? == .group_saved) found = std.mem.eql(u8, payload.change.?.group_saved.name, "Casa");
    }
    try expect(found);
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
    try equal(@as(u64, 0), api.memory.version);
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
