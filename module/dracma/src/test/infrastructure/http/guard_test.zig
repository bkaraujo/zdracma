const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const guards = @import("infrastructure/http/server/guard.zig");

test "only Entrar and Criar usuário need no session, and only what is of the API is known" {
    try expect(guards.public(.post, "/api/v1/sessions"));
    try expect(guards.public(.post, "/api/v1/users"));
    try expect(!guards.public(.get, "/index.html"));
    try expect(!guards.public(.get, "/api/v1/users"));
    try expect(!guards.public(.post, "/api/v1/ledgers"));
    try expect(guards.known("/api/v1/sessions"));
    for ([_][]const u8{ "/index.html", "/api/v1", "/api/v10/users", "/api//v1/admin/health", "//api/v1/users", "/api/v1//users" }) |path| {
        try expect(!guards.known(path));
    }
}

test "the token is the one of Authorization: Bearer" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const message = @import("commons/protocol/http/message.zig");
    var request: message.Request = .{ .method = .get, .path = "/" };
    try expect(guards.bearer(&request) == null);
    try expect(guards.ticketOf(&request) == null);
    try request.headers.set(arena.allocator(), "authorization", "Basic abc");
    try expect(guards.bearer(&request) == null);
    try request.headers.set(arena.allocator(), "authorization", "bearer ");
    try expect(guards.bearer(&request) == null);
    try request.headers.set(arena.allocator(), "authorization", "BEARER  abc ");
    try equalText("abc", guards.bearer(&request).?);
}

test "a route of a ledger names it, and what follows says what it needs" {
    try expect(guards.ledgerOf("/api/v1/ledgers") == null);
    try expect(guards.ledgerOf("/api/v1/ledgers/x/members") == null);
    const id = "01010101-0101-0101-0101-010101010101";
    const alone = guards.ledgerOf("/api/v1/ledgers/" ++ id).?;
    try equal(@as([16]u8, @splat(1)), alone.ledger);
    try equalText("", alone.tail);
    try equalText("/members", guards.ledgerOf("/api/v1/ledgers/" ++ id ++ "/members").?.tail);

    try equal(.manage, guards.needOf(.get, "/invitations"));
    try equal(.read, guards.needOf(.delete, "/members/x"));
    try equal(.manage, guards.needOf(.delete, ""));
    try equal(.read, guards.needOf(.get, ""));
    try equal(.read, guards.needOf(.head, ""));
    try equal(.write, guards.needOf(.patch, ""));
}

test "the routes of the administrator mode are /api/v1/admin and under it" {
    try expect(guards.administered("/api/v1/admin"));
    try expect(guards.administered("/api/v1/admin/health"));
    try expect(!guards.administered("/api/v1/administrators"));
    try expect(!guards.administered("/api/v1/ledgers"));
}

test "what writes in the database is told from what reads it or stays in the server" {
    try expect(guards.writes(.post, "/api/v1/users"));
    try expect(guards.writes(.delete, "/api/v1/ledgers/x"));
    try expect(guards.writes(.put, "/api/v1/ledgers/x/budget/2026/cells"));
    try expect(!guards.writes(.get, "/api/v1/ledgers"));
    try expect(!guards.writes(.head, "/api/v1/ledgers"));
    try expect(!guards.writes(.post, "/api/v1/sessions"));
    try expect(!guards.writes(.post, "/api/v1/settings"));
    try expect(!guards.writes(.post, guards.sudo_path));
    try expect(!guards.writes(.post, guards.reload_path));
    try expect(guards.writes(.put, guards.pause_path));
    try expect(!guards.writes(.get, guards.pause_path));
    try expect(guards.writes(.post, guards.totals_path));
    const casa = "/api/v1/ledgers/00000000-0000-0000-0000-000000000001";
    try expect(!guards.writes(.post, casa ++ "/import/review"));
    try expect(guards.writes(.post, casa ++ "/import/confirm"));
}
