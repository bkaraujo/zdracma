const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const Status = @import("commons/protocol/http/status.zig").Status;
const guards = @import("infrastructure/http/server/guard.zig");
const wire = @import("infrastructure/http/wire/access_wire.zig");

const other: [16]u8 = @splat(9);

/// The token of Bruno.
fn signIn(api: *Api) ![]const u8 {
    const body = try api.encoded(wire.Credentials{ .login = " 529.982.247-25 ", .password = "segredo123" });
    const response = try api.call(.post, guards.prefix ++ "/sessions", null, body);
    try equal(Status.created, response.status);
    const session = try api.decoded(wire.Session, response);
    try equalText("Bruno Araújo", session.name);
    return session.token;
}

/// The token of Ana, reader of Casa, opened as the sessions open it.
fn ana(api: *Api) ![]const u8 {
    const sessions = @import("infrastructure/http/server/sessions.zig");
    const token = try api.open.open(.of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, sessions.nowMs(api.open.io)));
    return api.allocator().dupe(u8, &token);
}

fn status(expected: Status, response: anytype) !void {
    try equal(expected, (try response).status);
}

fn refusedWith(api: *Api, expected: Status, key: []const u8, response: anytype) !void {
    const answered = try response;
    try equal(expected, answered.status);
    try equalText(key, (try api.decoded(wire.Refused, answered)).key);
}

test "Entrar opens a session that Sair ends; wrong passwords make the CPF wait" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const p = guards.prefix ++ "/sessions";

    const token = try signIn(&api);
    try status(.ok, api.call(.get, guards.prefix ++ "/ledgers", token, ""));
    try status(.no_content, api.call(.delete, p, token, ""));
    try status(.unauthorized, api.call(.get, guards.prefix ++ "/ledgers", token, ""));

    try status(.bad_request, api.call(.post, p, null, "\xff\xff"));
    const empty = try api.encoded(wire.Credentials{ .login = "", .password = "" });
    try refusedWith(&api, .unprocessable_content, "access.sign_in.empty", api.call(.post, p, null, empty));
    const wrong = try api.encoded(wire.Credentials{ .login = "52998224725", .password = "errada" });
    try refusedWith(&api, .unauthorized, "access.sign_in.refused", api.call(.post, p, null, wrong));
    try refusedWith(&api, .unauthorized, "access.sign_in.refused", api.call(.post, p, null, wrong));
    try refusedWith(&api, .too_many_requests, "access.sign_in.wait", api.call(.post, p, null, wrong));

    api.open.succeeded("52998224725");
    api.memory.anonymous = true;
    const right = try api.encoded(wire.Credentials{ .login = "529.982.247-25", .password = "segredo123" });
    try status(.internal_server_error, api.call(.post, p, null, right));
    try equal(@as(u32, 2), api.memory.commits);
    try equal(@as(u32, 3), api.memory.rollbacks);

    // What is no CPF has no password to check: refused every time, and kept nowhere.
    const nobody = try api.encoded(wire.Credentials{ .login = "bruno", .password = "errada" });
    for (0..4) |_| try refusedWith(&api, .unauthorized, "access.sign_in.refused", api.call(.post, p, null, nobody));
    try equal(@as(u32, 0), api.open.failures.count());
    // A password that could not be checked does not count; a wrong one does, even when what comes after it fails.
    api.memory.store.fails = error.NoDatabase;
    for (0..4) |_| try status(.internal_server_error, api.call(.post, p, null, right));
    api.memory.store.fails = null;
    api.memory.rollback_fails = error.NoDatabase;
    for (0..2) |_| try status(.internal_server_error, api.call(.post, p, null, wrong));
    try refusedWith(&api, .too_many_requests, "access.sign_in.wait", api.call(.post, p, null, right));
}

test "Entrar logs the CPF of who signed in, at info, and of a wrong password only that it was refused" {
    const logger = @import("commons/logger.zig");
    const memory_channel = @import("commons/logger/memory_channel.zig");
    var sink = memory_channel.MemoryChannel.init(std.testing.allocator);
    defer sink.deinit();
    logger.setChannel(sink.channel());
    defer logger.deinit();
    logger.setLevel(.info);
    var api: Api = undefined;
    try api.init();
    defer api.deinit();

    const wrong = try api.encoded(wire.Credentials{ .login = "52998224725", .password = "errada" });
    try status(.unauthorized, api.call(.post, guards.prefix ++ "/sessions", null, wrong));
    try equal(1, sink.count());
    try expect(std.mem.endsWith(u8, sink.line(0), " - sign in refused"));
    _ = try signIn(&api);
    try equal(2, sink.count());
    try expect(std.mem.endsWith(u8, sink.line(1), " - usuário autenticado 529.982.247-25"));
}

test "Criar usuário is open unless the server closed it" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    api.codeFor("11144477735");
    const p = guards.prefix ++ "/users";
    const user = try api.encoded(wire.NewUser{ .login = "111.444.777-35", .name = "Ana", .password = "segredo123", .repeat = "segredo123", .code = Api.code });

    try status(.created, api.call(.post, p, null, user));
    try status(.bad_request, api.call(.post, p, null, "\xff"));
    api.memory.store.fails = error.AlreadyExists;
    try refusedWith(&api, .conflict, "access.user.exists", api.call(.post, p, null, user));
    api.memory.store.fails = error.NoDatabase;
    try status(.internal_server_error, api.call(.post, p, null, user));
    api.routes.signup = false;
    try refusedWith(&api, .forbidden, "access.signup.closed", api.call(.post, p, null, user));
    try equal(@as(u32, 1), api.memory.commits);
}

test "a commit that fails is never answered as kept, and a change that lost to another is a conflict" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    api.codeFor("11144477735");
    const users = guards.prefix ++ "/users";
    const ledgers = guards.prefix ++ "/ledgers";
    const user = try api.encoded(wire.NewUser{ .login = "111.444.777-35", .name = "Ana", .password = "segredo123", .repeat = "segredo123", .code = Api.code });
    const name = try api.encoded(wire.Name{ .name = "Praia" });
    const commits = api.memory.commits;

    api.memory.commit_fails = error.ConnectionLost;
    try status(.service_unavailable, api.call(.post, users, null, user));
    try status(.service_unavailable, api.call(.post, ledgers, token, name));
    try status(.service_unavailable, api.call(.get, ledgers, token, ""));
    const credentials = try api.encoded(wire.Credentials{ .login = "529.982.247-25", .password = "segredo123" });
    const open = api.open.stats(0).open;
    try status(.service_unavailable, api.call(.post, guards.prefix ++ "/sessions", null, credentials));
    try equal(open, api.open.stats(0).open);
    api.memory.commit_fails = error.Conflict;
    try refusedWith(&api, .conflict, "ledger.changed", api.call(.post, ledgers, token, name));
    api.memory.commit_fails = null;
    api.memory.store.fails = error.Conflict;
    try refusedWith(&api, .conflict, "ledger.changed", api.call(.post, ledgers, token, name));
    try equal(commits, api.memory.commits);
}

test "the lists of the user and its ledgers" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const p = guards.prefix;

    const ledgers = try api.decoded(wire.Ledgers, try api.call(.get, p ++ "/ledgers", token, ""));
    try equal(@as(usize, 2), ledgers.items.len);
    try equal(wire.Role.owner, ledgers.items[0].role);
    const invitations = try api.decoded(wire.Invitations, try api.call(.get, p ++ "/invitations", token, ""));
    try equalText("Viagem", invitations.items[0].ledger);
    const members = try api.decoded(wire.Members, try api.call(.get, try api.route("/ledgers/{s}/members", memory.casa), token, ""));
    try expect(members.items[0].me);
    const pendings = try api.decoded(wire.Pendings, try api.call(.get, try api.route("/ledgers/{s}/invitations", memory.casa), token, ""));
    try equalText("***.444.777-**", pendings.items[0].login);

    api.memory.store.fail_lists = true;
    try status(.internal_server_error, api.call(.get, p ++ "/ledgers", token, ""));
    try status(.internal_server_error, api.call(.get, try api.route("/ledgers/{s}/members", memory.casa), token, ""));
}

test "the ledgers: create, answer, rename, invite, revoke, take out and remove" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const p = guards.prefix;
    const casa = memory.casa;

    try status(.created, api.call(.post, p ++ "/ledgers", token, try api.encoded(wire.Name{ .name = "Viagem" })));
    try refusedWith(&api, .conflict, "access.ledger.name.taken", api.call(.post, p ++ "/ledgers", token, try api.encoded(wire.Name{ .name = "casa" })));
    try status(.no_content, api.call(.post, try api.route("/invitations/{s}", @splat(3)), token, try api.encoded(wire.Answer{ .accept = true })));
    try status(.no_content, api.call(.patch, try api.route("/ledgers/{s}", casa), token, try api.encoded(wire.Name{ .name = "Lar" })));
    try refusedWith(&api, .unprocessable_content, "access.ledger.name.required", api.call(.patch, try api.route("/ledgers/{s}", casa), token, ""));
    const invite = try api.encoded(wire.Invite{ .login = "111.444.777-35", .role = .reader });
    try status(.created, api.call(.post, try api.route("/ledgers/{s}/invitations", casa), token, invite));
    try refusedWith(&api, .unprocessable_content, "access.invite.role", api.call(.post, try api.route("/ledgers/{s}/invitations", casa), token, ""));
    const revoke = try std.fmt.allocPrint(api.allocator(), "{s}/00000000-0000-0000-0000-000000000005", .{try api.route("/ledgers/{s}/invitations", casa)});
    try status(.no_content, api.call(.delete, revoke, token, ""));
    const member = try std.fmt.allocPrint(api.allocator(), "{s}/06060606-0606-0606-0606-060606060606", .{try api.route("/ledgers/{s}/members", casa)});
    try status(.no_content, api.call(.delete, member, token, ""));
    api.memory.store.fails = error.NotFound;
    try refusedWith(&api, .not_found, "access.member.gone", api.call(.delete, member, token, ""));
    api.memory.store.fails = null;
    try status(.no_content, api.call(.delete, try api.route("/ledgers/{s}", casa), token, try api.encoded(wire.Removal{ .name = "Casa", .typed = "Lar" })));
    try equal(@as(u32, 7), api.memory.store.writes);
}

test "a body or an id that is not one is refused before any transaction" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const p = guards.prefix;
    const casa = memory.casa;
    const begun = api.memory.commits + api.memory.rollbacks;

    try status(.bad_request, api.call(.post, p ++ "/ledgers", token, "\xff"));
    try status(.bad_request, api.call(.post, try api.route("/invitations/{s}", @splat(3)), token, "\xff"));
    try status(.not_found, api.call(.post, p ++ "/invitations/x", token, ""));
    try status(.bad_request, api.call(.patch, try api.route("/ledgers/{s}", casa), token, "\xff"));
    try status(.not_found, api.call(.patch, p ++ "/ledgers/x", token, ""));
    try status(.bad_request, api.call(.delete, try api.route("/ledgers/{s}", casa), token, "\xff"));
    try status(.not_found, api.call(.delete, p ++ "/ledgers/x", token, ""));
    try status(.not_found, api.call(.get, p ++ "/ledgers/x/members", token, ""));
    try status(.not_found, api.call(.delete, p ++ "/ledgers/x/members/y", token, ""));
    try status(.not_found, api.call(.delete, try api.route("/ledgers/{s}/members/y", casa), token, ""));
    try status(.bad_request, api.call(.post, try api.route("/ledgers/{s}/invitations", casa), token, "\xff"));
    try status(.not_found, api.call(.post, p ++ "/ledgers/x/invitations", token, ""));
    try status(.not_found, api.call(.delete, try api.route("/ledgers/{s}/invitations/y", casa), token, ""));
    try equal(begun, api.memory.commits + api.memory.rollbacks);
}

test "the guard keeps each user to its own ledgers and to what its role allows" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try ana(&api);
    const casa = memory.casa;

    try status(.ok, api.call(.get, try api.route("/ledgers/{s}/members", casa), token, ""));
    try status(.not_found, api.call(.get, try api.route("/ledgers/{s}/members", other), token, ""));
    try status(.forbidden, api.call(.get, try api.route("/ledgers/{s}/invitations", casa), token, ""));
    try status(.forbidden, api.call(.patch, try api.route("/ledgers/{s}", casa), token, ""));
    const bruno = try std.fmt.allocPrint(api.allocator(), "{s}/02020202-0202-0202-0202-020202020202", .{try api.route("/ledgers/{s}/members", casa)});
    try refusedWith(&api, .conflict, "access.denied", api.call(.delete, bruno, token, ""));
    try status(.unauthorized, api.call(.get, guards.prefix ++ "/ledgers", null, ""));
    try status(.unauthorized, api.call(.get, guards.prefix ++ "/ledgers", "nada", ""));
    try status(.not_found, api.call(.get, "/x", null, ""));
    api.memory.role_fails = error.NoDatabase;
    try std.testing.expectError(error.NoDatabase, api.call(.get, try api.route("/ledgers/{s}/members", casa), token, ""));
}

test "only the routes that carry a file, or its lines, take a large body" {
    const ledger = guards.prefix ++ "/ledgers/0190b5a0-0000-7000-8000-000000000001";
    for ([_][]const u8{ "/import/review", "/import/confirm", "/changes" }) |tail| {
        const path = try std.mem.concat(std.testing.allocator, u8, &.{ ledger, tail });
        defer std.testing.allocator.free(path);
        try std.testing.expectEqual(guards.large_body, guards.bodyOf("POST", path));
        try std.testing.expectEqual(null, guards.bodyOf("PUT", path));
    }
    try std.testing.expectEqual(null, guards.bodyOf("POST", ledger ++ "/transactions"));
    try std.testing.expectEqual(null, guards.bodyOf("POST", guards.prefix ++ "/sessions"));
}

test "Entrar and Criar usuário take only a body said to be Protocol Buffers, as no other site can send" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const credentials = try api.encoded(wire.Credentials{ .login = "529.982.247-25", .password = "segredo123" });
    const open = api.open.stats(0).open;
    for ([_][]const u8{ "/sessions", "/users" }) |route| {
        const path = try std.mem.concat(api.allocator(), u8, &.{ guards.prefix, route });
        for ([_]?[]const u8{ null, "text/plain", "application/x-www-form-urlencoded", "multipart/form-data; boundary=x" }) |said| {
            try status(.unsupported_media_type, api.callAs(path, said, credentials));
        }
    }
    try equal(open, api.open.stats(0).open);
    try status(.created, api.callAs(guards.prefix ++ "/sessions", "Application/X-Protobuf; x=y", credentials));
}

test "past the guard without its ticket, nothing but Entrar and Criar usuário answers" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const casa = memory.casa;
    const id = "/00000000-0000-0000-0000-000000000003";

    const Method = @import("commons/protocol/http/method.zig").Method;
    const calls = [_]struct { Method, []const u8 }{
        .{ .delete, guards.prefix ++ "/sessions" },
        .{ .get, guards.prefix ++ "/ledgers" },
        .{ .post, guards.prefix ++ "/ledgers" },
        .{ .get, guards.prefix ++ "/invitations" },
        .{ .post, guards.prefix ++ "/invitations" ++ id },
        .{ .patch, try api.route("/ledgers/{s}", casa) },
        .{ .delete, try api.route("/ledgers/{s}", casa) },
        .{ .get, try api.route("/ledgers/{s}/members", casa) },
        .{ .delete, try api.route("/ledgers/{s}/members" ++ id, casa) },
        .{ .get, try api.route("/ledgers/{s}/invitations", casa) },
        .{ .post, try api.route("/ledgers/{s}/invitations", casa) },
        .{ .delete, try api.route("/ledgers/{s}/invitations" ++ id, casa) },
    };
    for (calls) |call| try status(.unauthorized, api.bypass(call[0], call[1], null, ""));

    const ticket: guards.Ticket = .{
        .actor = .{ .user = memory.ana, .ledger = other, .role = .owner },
        .session = .of(memory.ana, .{ .login = "ana", .name = "Ana" }, 0),
        .token = "",
    };
    try status(.not_found, api.bypass(.get, try api.route("/ledgers/{s}/members", casa), &ticket, ""));
    try equal(@as(u32, 1), api.memory.rollbacks);
}

test "Configuração: the preferences checked by the rule of the desktop, kept with the account and given back as kept" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const opened = try api.open.open(.of(@import("../../application/memory_access.zig").bruno, .{ .login = "x", .name = "X" }, @import("infrastructure/http/server/sessions.zig").nowMs(api.open.io)));
    const token = try api.allocator().dupe(u8, &opened);
    const path = "/api/v1/settings";
    const sent = [_]wire.Setting{ .{ .name = "DURATION_TOAST", .value = " +7 " }, .{ .name = "TOAST_POSITION", .value = "2" }, .{ .name = "TOAST_LIMIT", .value = "5" } };
    const answered = try api.call(.post, path, token, try api.encoded(wire.Settings{ .settings = &sent }));
    try std.testing.expectEqual(Status.ok, answered.status);
    const kept = try api.decoded(wire.Settings, answered);
    try std.testing.expectEqualStrings("7", kept.settings[0].value);
    try std.testing.expectEqualStrings("TOAST_LIMIT", kept.settings[2].name);
    try equalText("7", api.memory.store.preference("DURATION_TOAST"));
    try equal(@as(u32, 1), api.memory.commits);
    const read = try api.decoded(wire.Settings, try api.call(.get, path, token, ""));
    try equal(@as(usize, 3), read.settings.len);
    try equalText("2", read.settings[1].value);
    // Refused, none is kept.
    const mixed = [_]wire.Setting{ .{ .name = "THEME", .value = "dark" }, .{ .name = "THEME", .value = "blue" } };
    try refusedWith(&api, .unprocessable_content, "settings.THEME.invalid", api.call(.post, path, token, try api.encoded(wire.Settings{ .settings = &mixed })));
    try equalText("", api.memory.store.preference("THEME"));
    try equal(@as(u32, 1), api.memory.rollbacks);
    for ([_]@import("commons/protocol/http/method.zig").Method{ .get, .post }) |method| try status(.unauthorized, api.bypass(method, path, null, ""));
    const bad = [_]wire.Setting{.{ .name = "DURATION_TOAST", .value = "61" }};
    const refused = try api.call(.post, path, token, try api.encoded(wire.Settings{ .settings = &bad }));
    try std.testing.expectEqual(Status.unprocessable_content, refused.status);
    const said = try api.decoded(wire.Refused, refused);
    try std.testing.expectEqualStrings("settings.DURATION_TOAST.range", said.key);
    try std.testing.expectEqualStrings("60", said.params[1].value);
    const unknown = [_]wire.Setting{.{ .name = "COLOR", .value = "1" }};
    try std.testing.expectEqual(Status.not_found, (try api.call(.post, path, token, try api.encoded(wire.Settings{ .settings = &unknown }))).status);
    try std.testing.expectEqual(Status.bad_request, (try api.call(.post, path, token, "\xff")).status);
    try std.testing.expectEqual(Status.unauthorized, (try api.call(.post, path, null, "")).status);
}

test "without the claim on the database nothing is written; who reads, enters and leaves still does" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    var held = true;
    api.guard.claim = .{ .context = &held, .held_fn = Api.heldOf };
    const token = try signIn(&api);
    const ledgers = guards.prefix ++ "/ledgers";
    const name = try api.encoded(wire.Name{ .name = "Praia" });
    try status(.created, api.call(.post, ledgers, token, name));
    const commits = api.memory.commits;

    held = false;
    const user = try api.encoded(wire.NewUser{ .login = "111.444.777-35", .name = "Ana", .password = "segredo123", .repeat = "segredo123", .code = Api.code });
    try refusedWith(&api, .locked, "storage.unclaimed", api.call(.post, ledgers, token, name));
    try refusedWith(&api, .locked, "storage.unclaimed", api.call(.post, guards.prefix ++ "/users", null, user));
    try equal(commits, api.memory.commits);
    try status(.ok, api.call(.get, ledgers, token, ""));
    _ = try signIn(&api);
    held = true;
    try status(.created, api.call(.post, ledgers, token, name));
}

test "without the database a request is answered 503, from the guard on; what fails otherwise is a 500" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const members = guards.prefix ++ "/ledgers/02020202-0202-0202-0202-020202020202/members";
    for ([_]anyerror{ error.CreateFailed, error.Timeout, error.Closed, error.ConnectionLost }) |lost| {
        api.memory.role_fails = lost;
        try status(.service_unavailable, api.call(.get, members, token, ""));
    }
    const answers = @import("infrastructure/http/server/answers.zig");
    try equal(Status.internal_server_error, answers.failure(error.Boom).status);
}

test "Criar usuário asks for the code of the CPF, and wrong codes in a row make the CPF wait" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const p = guards.prefix ++ "/users";
    var user: wire.NewUser = .{ .login = "111.444.777-35", .name = "Ana", .password = "segredo123", .repeat = "segredo123" };

    try refusedWith(&api, .unprocessable_content, "access.code.required", api.call(.post, p, null, try api.encoded(user)));
    // What is no CPF is refused and never counted.
    const none = try api.encoded(wire.NewUser{ .login = "x", .name = "Ana", .password = "segredo123", .repeat = "segredo123" });
    try refusedWith(&api, .unprocessable_content, "access.login.invalid", api.call(.post, p, null, none));
    user.code = "K7QM";
    try refusedWith(&api, .unprocessable_content, "access.code.invalid", api.call(.post, p, null, try api.encoded(user)));
    api.codeFor("11144477735");
    user.code = "AAAA-AAAA";
    // A wrong one (`max_failures` is 2 here), and the CPF waits, even with the right one.
    try refusedWith(&api, .conflict, "access.code.invalid", api.call(.post, p, null, try api.encoded(user)));
    user.code = Api.code;
    try refusedWith(&api, .too_many_requests, "access.sign_in.wait", api.call(.post, p, null, try api.encoded(user)));
    api.open.succeeded("11144477735");
    try status(.created, api.call(.post, p, null, try api.encoded(user)));
    try equal(@as(u32, 1), api.memory.commits);
}
