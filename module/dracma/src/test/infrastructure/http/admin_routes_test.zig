const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const memory = @import("../../application/memory_access.zig");
const Api = @import("api.zig").Api;
const http = @import("commons/protocol/http.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const access_wire = @import("infrastructure/http/wire/access_wire.zig");
const wire = @import("infrastructure/http/wire/admin_wire.zig");

const health_path = guards.admin_prefix ++ "/health";

/// The token of Bruno, an administrator, signed in as Entrar does it.
fn signIn(api: *Api) ![]const u8 {
    const body = try api.encoded(access_wire.Credentials{ .login = "529.982.247-25", .password = "segredo123" });
    const session = try api.decoded(access_wire.Session, try api.call(.post, guards.prefix ++ "/sessions", null, body));
    try expect(session.admin);
    return session.token;
}

fn refusedWith(api: *Api, expected: http.Status, key: []const u8, response: anytype) !void {
    const answered = try response;
    try equal(expected, answered.status);
    try equalText(key, (try api.decoded(access_wire.Refused, answered)).key);
}

fn password(api: *Api, text: []const u8) ![]const u8 {
    return api.encoded(wire.Password{ .password = text });
}

test "only an administrator reaches the mode, and the health only in the mode" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    try equal(http.Status.unauthorized, (try api.call(.get, health_path, null, "")).status);
    const ana = try api.open.open(.of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, sessions.nowMs(api.open.io)));
    try equal(http.Status.not_found, (try api.call(.get, guards.sudo_path, &ana, "")).status);
    try refusedWith(&api, .forbidden, "admin.sudo.required", api.call(.get, health_path, token, ""));
    const state = try api.decoded(wire.Sudo, try api.call(.get, guards.sudo_path, token, ""));
    try equal(@as(u64, 0), state.remaining_ms);
    try equal(@as(u64, 15 * 60_000), state.lasts_ms);
}

test "the health does not open by a path written in another way, nor past the guard" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    for ([_][]const u8{ "/api//v1/admin/health", "//api/v1/admin/health", "/api/v1//admin/health", "/api/v1/admin//health" }) |path| {
        try equal(http.Status.not_found, (try api.call(.get, path, null, "")).status);
        try equal(http.Status.not_found, (try api.bypass(.get, path, null, "")).status);
    }
    try equal(http.Status.unauthorized, (try api.bypass(.get, health_path, null, "")).status);
    var session: sessions.Session = .of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, 0);
    const common: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = session, .token = "x" };
    try equal(http.Status.not_found, (try api.bypass(.get, health_path, &common, "")).status);
    session.admin = true;
    const off: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = session, .token = "x" };
    try refusedWith(&api, .forbidden, "admin.sudo.required", api.bypass(.get, health_path, &off, ""));
}

test "the password typed again enters the mode; wrong ones make the CPF wait; leaving ends it" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const p = guards.sudo_path;
    try equal(http.Status.bad_request, (try api.call(.post, p, token, "\xff\xff")).status);
    try refusedWith(&api, .unprocessable_content, "admin.password.empty", api.call(.post, p, token, try password(&api, "")));
    try refusedWith(&api, .forbidden, "admin.password.refused", api.call(.post, p, token, try password(&api, "errada")));
    try refusedWith(&api, .forbidden, "admin.password.refused", api.call(.post, p, token, try password(&api, "errada")));
    try refusedWith(&api, .too_many_requests, "admin.password.wait", api.call(.post, p, token, try password(&api, "segredo123")));
    api.open.succeeded("52998224725");

    const entered = try api.decoded(wire.Sudo, try api.call(.post, p, token, try password(&api, "segredo123")));
    try equal(@as(u64, 15 * 60_000), entered.remaining_ms);
    try equalText("", entered.until);
    const health = try api.decoded(wire.Health, try api.call(.get, health_path, token, ""));
    try equalText("Processo", health.cards[0].title);
    try equal(@as(usize, 5), health.minutes.len);
    try equal(wire.NoticeLevel.failure, health.notices[0].level);
    try expect((try api.decoded(wire.Sudo, try api.call(.get, p, token, ""))).remaining_ms > 0);

    try equal(http.Status.no_content, (try api.call(.delete, p, token, "")).status);
    try refusedWith(&api, .forbidden, "admin.sudo.required", api.call(.get, health_path, token, ""));
}

test "the end of the mode in local time, where the server tells it; a storage that fails is a 500" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const processes = @import("infrastructure/health/process.zig");
    const process = processes.Process.begin(std.testing.io, null);
    api.admin.process = &process;
    const token = try signIn(&api);
    const entered = try api.decoded(wire.Sudo, try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123")));
    try equal(@as(usize, 5), entered.until.len);
    api.memory.store.fails = error.ConnectionLost;
    try equal(http.Status.service_unavailable, (try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123"))).status);
    api.memory.store.fails = null;
    api.memory.rollback_fails = error.NoDatabase;
    try equal(http.Status.internal_server_error, (try api.call(.post, guards.sudo_path, token, try password(&api, "errada"))).status);
    // It counts, though the answer did not say so.
    try equal(@as(u32, 1), api.open.failures.count());
    api.memory.rollback_fails = null;
    api.memory.store.fails = error.NoDatabase;
    try equal(http.Status.internal_server_error, (try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123"))).status);
}

test "without the guard's ticket, or with a session gone, the routes answer 401" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    for ([_]http.Method{ .get, .post, .delete }) |method| {
        try equal(http.Status.unauthorized, (try api.bypass(method, guards.sudo_path, null, try password(&api, "x"))).status);
    }
    const session: sessions.Session = .of(memory.bruno, .{ .login = "52998224725", .name = "Bruno Araújo", .admin = true }, 0);
    const ticket: guards.Ticket = .{ .actor = .{ .user = memory.bruno }, .session = session, .token = "gone" };
    try equal(http.Status.unauthorized, (try api.bypass(.post, guards.sudo_path, &ticket, try password(&api, "segredo123"))).status);
}

test "the totals are recalculated only by an administrator in the mode, and the health then tells the last one" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const path = guards.totals_path;
    try refusedWith(&api, .forbidden, "admin.sudo.required", api.call(.post, path, token, ""));
    try equal(http.Status.unauthorized, (try api.bypass(.post, path, null, "")).status);
    var session: sessions.Session = .of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, 0);
    session.admin = true;
    const outside: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = session, .token = "x" };
    try equal(http.Status.forbidden, (try api.bypass(.post, path, &outside, "")).status);

    _ = try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123"));
    api.totals.found.fixed = 4;
    const found = try api.decoded(wire.Recount, try api.call(.post, path, token, ""));
    try equal(@as(u32, 3), found.ledgers);
    try equal(@as(u32, 4), found.fixed);
    const health = try api.decoded(wire.Health, try api.call(.get, health_path, token, ""));
    try equalText("hoje, 09:05", health.totals.?.when);
    try expect(health.totals.?.wrong);
    api.totals.fails = true;
    try refusedWith(&api, .service_unavailable, "admin.totals.failed", api.call(.post, path, token, ""));
}

test "an administrator in the mode generates the code of a CPF, shown once, which Criar usuário takes" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const path = guards.admin_prefix ++ "/signup-codes";
    const asked = try api.encoded(wire.CodeRequest{ .login = "111.444.777-35" });

    try refusedWith(&api, .forbidden, "admin.sudo.required", api.call(.post, path, token, asked));
    try equal(http.Status.unauthorized, (try api.bypass(.post, path, null, asked)).status);
    var session: sessions.Session = .of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, 0);
    session.admin = true;
    const outside: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = session, .token = "x" };
    try equal(http.Status.forbidden, (try api.bypass(.post, path, &outside, asked)).status);

    _ = try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123"));
    try equal(http.Status.bad_request, (try api.call(.post, path, token, "\xff")).status);
    const wrong = try api.encoded(wire.CodeRequest{ .login = "111.444.777-36" });
    try refusedWith(&api, .unprocessable_content, "access.login.invalid", api.call(.post, path, token, wrong));
    const made = try api.decoded(wire.Code, try api.call(.post, path, token, asked));
    try equal(@as(usize, 9), made.code.len);
    try equalText("111.444.777-35", made.login);
    try equalText("", made.until);
    // With the clock of the process, when it ends.
    var recent: @import("commons/logger/recent_channel.zig").RecentChannel = .{};
    const process = @import("infrastructure/health/process.zig").Process.begin(std.testing.io, &recent);
    api.admin.process = &process;
    const again = try api.decoded(wire.Code, try api.call(.post, path, token, asked));
    try equal(@as(usize, 5), again.until.len);

    const user: access_wire.NewUser = .{
        .login = "11144477735",
        .name = "Ana",
        .password = "segredo123",
        .repeat = "segredo123",
        .code = again.code,
    };
    try equal(http.Status.created, (try api.call(.post, guards.prefix ++ "/users", null, try api.encoded(user))).status);
}

test "F5: a session goes on once in each pause, and is told how long to wait; it costs no transaction" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const done = api.memory.commits + api.memory.rollbacks;
    try equal(http.Status.no_content, (try api.call(.post, guards.reload_path, token, "")).status);
    const refused = try api.call(.post, guards.reload_path, token, "");
    try equal(http.Status.too_many_requests, refused.status);
    const why = try api.decoded(access_wire.Refused, refused);
    try equalText("shell.reload.wait", why.key);
    try equalText("seconds", why.params[0].name);
    try expect(try std.fmt.parseInt(u32, why.params[0].value, 10) <= 5);
    try equal(done, api.memory.commits + api.memory.rollbacks);
    // What is not a reload does not wait, nor another session.
    try equal(http.Status.ok, (try api.call(.get, guards.prefix ++ "/ledgers", token, "")).status);
    try equal(http.Status.no_content, (try api.call(.post, guards.reload_path, try signIn(&api), "")).status);
    try equal(http.Status.unauthorized, (try api.call(.post, guards.reload_path, null, "")).status);
    try equal(http.Status.unauthorized, (try api.bypass(.post, guards.reload_path, null, "")).status);
}

test "an administrator in the mode changes the pause between reloads, kept and in force at once" {
    var api: Api = undefined;
    try api.init();
    defer api.deinit();
    const token = try signIn(&api);
    const typed = try api.encoded(wire.PauseTyped{ .seconds = "12" });
    try refusedWith(&api, .forbidden, "admin.sudo.required", api.call(.put, guards.pause_path, token, typed));
    try equal(http.Status.unauthorized, (try api.bypass(.put, guards.pause_path, null, typed)).status);
    var session: sessions.Session = .of(memory.ana, .{ .login = "ana", .name = "Ana Souza" }, 0);
    session.admin = true;
    const outside: guards.Ticket = .{ .actor = .{ .user = memory.ana }, .session = session, .token = "x" };
    try equal(http.Status.forbidden, (try api.bypass(.put, guards.pause_path, &outside, typed)).status);

    const entered = try api.decoded(wire.Sudo, try api.call(.post, guards.sudo_path, token, try password(&api, "segredo123")));
    try equal(@as(u32, 5), entered.reload_pause_s);
    try equal(http.Status.bad_request, (try api.call(.put, guards.pause_path, token, "\xff")).status);
    const long = try api.encoded(wire.PauseTyped{ .seconds = "61" });
    try refusedWith(&api, .unprocessable_content, "admin.reload.pause.invalid", api.call(.put, guards.pause_path, token, long));
    try equal(@as(u32, 5), api.open.reloadPause());
    // One that is not kept is not in force.
    api.memory.commit_fails = error.NoDatabase;
    try equal(http.Status.internal_server_error, (try api.call(.put, guards.pause_path, token, typed)).status);
    try equal(@as(u32, 5), api.open.reloadPause());
    api.memory.commit_fails = null;
    try equal(@as(u32, 12), (try api.decoded(wire.Pause, try api.call(.put, guards.pause_path, token, typed))).seconds);
    try equal(@as(?u32, 12), api.memory.store.reload_pause_s);
    try equal(@as(u32, 12), (try api.decoded(wire.Sudo, try api.call(.get, guards.sudo_path, token, ""))).reload_pause_s);
}
