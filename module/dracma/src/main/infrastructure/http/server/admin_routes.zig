//! The routes of the administrator mode (Administração), under `/api/v1/admin`, in Protocol Buffers
//! (`infrastructure/http/wire/admin_wire.zig`). The guard lets in only a user of `dracma.admin.cpfs`, and, apart from
//! `/admin/sudo`, only while the mode is on:
//!
//! - `GET /admin/sudo`: how long the mode still lasts (0 when off).
//! - `POST /admin/sudo`: the password typed again enters the mode for `dracma.admin.sudo_ms`. It is checked as Entrar
//!   checks it (the hash read in a short transaction, compared without a connection held), and a wrong one counts
//!   with the wrong ones of Entrar: from `max_failures` in a row the login waits (429).
//! - `DELETE /admin/sudo`: leaves the mode.
//! - `GET /admin/health`: the health of the server, ready to show (`domain/admin/health.zig`). The route checks the
//!   administrator and the mode again, whatever let the request in.
//! - `PUT /admin/reload-pause`: the pause between two reloads (F5) of a session, for everyone, kept in the database over
//!   `dracma.server.session.reload_pause_s`. Another server on the same database takes it when it starts.
//! - `POST /admin/totals`: sums the totals by month of every ledger again (`application/usecases/recounts.zig`) and
//!   answers how many were wrong; one that fails is a 503 `admin.totals.failed`.
//! - `POST /admin/signup-codes`: makes the sign-up code of a CPF, told only in this answer.
const std = @import("std");

const AdminUseCase = @import("application/usecases/admin_use_case.zig").AdminUseCase;
const http = @import("commons/protocol/http.zig");
const WebRequest = @import("commons/web/request.zig").WebRequest;
const Router = @import("commons/web/router.zig").Router;
const answers = @import("infrastructure/http/server/answers.zig");
const backends = @import("infrastructure/http/server/backend.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const wire = @import("infrastructure/http/wire/admin_wire.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server";

/// What the routes of the administrator mode work with. Each handler gets it back as its context.
pub const AdminRoutes = struct {
    sessions: *sessions.Sessions,
    backend: backends.Backend,
    use_case: AdminUseCase,
    /// Tells when the mode ends, in local time; none, the client is not told.
    process: ?*const @import("infrastructure/health/process.zig").Process = null,

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *AdminRoutes, router: *Router) !void {
        // The method, the path and the handler of each route.
        const table = [_]struct { http.Method, []const u8, Call }{
            .{ .get, guards.sudo_path, state },
            .{ .post, guards.sudo_path, enter },
            .{ .delete, guards.sudo_path, leave },
            .{ .get, guards.admin_prefix ++ "/health", health },
            .{ .post, guards.admin_prefix ++ "/signup-codes", signupCode },
            .{ .put, guards.pause_path, reloadPause },
            .{ .post, guards.totals_path, recount },
        };
        inline for (table) |row| {
            const handler: @import("commons/web/route.zig").Handler = .{ .context = self, .call = comptime answers.contested(row[2]) };
            try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = answers.Call;

fn of(context: ?*anyopaque) *AdminRoutes {
    return @ptrCast(@alignCast(context));
}

fn state(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    const now = sessions.nowMs(self.sessions.io);
    return sudo(self, req, @max(ticket.session.sudo_until_ms - now, 0));
}

/// How long the mode still lasts, and when it ends.
fn sudo(self: *AdminRoutes, req: *WebRequest, left_ms: i64) !http.Response {
    const until = if (self.process) |process| try process.minuteAgo(req.arena, -left_ms) else "";
    const sent: wire.Sudo = .{
        .remaining_ms = @intCast(left_ms),
        .until = if (left_ms > 0) until else "",
        .lasts_ms = self.use_case.sudo_ms,
        .reload_pause_s = self.sessions.reloadPause(),
    };
    return answers.encode(req.arena, .ok, sent);
}

/// The password typed again: the mode on, or why not.
fn enter(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    const body = answers.decode(wire.Password, req) orelse return http.Response.init(.bad_request, "");

    const admin = @import("domain/admin/admin.zig");
    if (admin.checkPassword(body.password)) |refusal| return answers.refused(req.arena, refusal, .unprocessable_content);
    const login = ticket.session.login();
    const now = sessions.nowMs(self.sessions.io);
    if (!try self.sessions.attempt(login, now)) return answers.refused(req.arena, admin.wait, .too_many_requests);
    // Until the password is told wrong, whatever fails takes the attempt back.
    var wrong = false;
    errdefer if (!wrong) self.sessions.forgive(login);

    const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.abandon();
    const checked: AccessUseCase = .{ .directory = unit.directory };
    const outcome = try checked.authenticate(login, body.password);
    wrong = outcome == .refused;
    try unit.finish(false);
    if (wrong) {
        self.use_case.answered(false);
        return answers.refused(req.arena, admin.refused_password, .forbidden);
    }
    self.sessions.succeeded(login);
    const until = self.use_case.until(now);
    if (!self.sessions.elevate(ticket.token, until)) return http.Response.init(.unauthorized, "");
    self.use_case.answered(true);
    return sudo(self, req, until - now);
}

fn leave(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    self.sessions.lower(ticket.token);
    return http.Response.noContent();
}

/// A new code of Criar usuário for the CPF asked, shown only here.
fn signupCode(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const body = answers.decode(wire.CodeRequest, req) orelse return http.Response.init(.bad_request, "");

    const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.abandon();
    const use_case: AccessUseCase = .{ .directory = unit.directory };
    const issued = switch (try use_case.issueCode(self.sessions.io, body.login)) {
        .done => |issued| issued,
        .refused => |why| {
            try unit.finish(false);
            return answers.refused(req.arena, why, .unprocessable_content);
        },
    };
    const lasts: i64 = @intCast(issued.lasts_ms);
    const until = if (self.process) |process| try process.minuteAgo(req.arena, -lasts) else "";
    const sent: wire.Code = .{ .code = &issued.code, .login = issued.login.text(), .until = until };
    const response = try answers.encode(req.arena, .created, sent);
    try unit.finish(true);
    @import("commons/logger.zig").info(module_name, "signup code generated", .{});
    return response;
}

fn health(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const report = try self.use_case.report(req.arena);
    return answers.encode(req.arena, .ok, try wire.of(req.arena, report));
}

/// The pause between reloads, kept and then in force; what is no pause is refused, and the one there was stays.
fn reloadPause(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const body = answers.decode(wire.PauseTyped, req) orelse return http.Response.init(.bad_request, "");

    const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.abandon();
    const use_case: AccessUseCase = .{ .directory = unit.directory };
    const seconds = switch (try use_case.keepReloadPause(body.seconds)) {
        .done => |seconds| seconds,
        .refused => |why| {
            try unit.finish(false);
            return answers.refused(req.arena, why, .unprocessable_content);
        },
    };
    const response = try answers.encode(req.arena, .ok, wire.Pause{ .seconds = seconds });
    try unit.finish(true);
    self.sessions.setReloadPause(seconds);
    return response;
}

fn recount(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const found = self.use_case.recounts.run(req.arena) catch |err| {
        @import("commons/logger.zig").warn(module_name, "totals not recalculated: {t}", .{err});
        return answers.refused(req.arena, @import("domain/admin/admin.zig").recount_failed, .service_unavailable);
    };
    return answers.encode(req.arena, .ok, wire.Recount{ .ledgers = found.ledgers, .fixed = found.fixed });
}
