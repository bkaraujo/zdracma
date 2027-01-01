//! The functions of `server/admin_routes`; the types name the ones that are their methods.
const http = @import("commons/protocol/http.zig");
const web = @import("commons/web.zig");
const types = @import("infrastructure/http/server/admin_routes/types.zig");
const AdminRoutes = types.AdminRoutes;
const answers = @import("infrastructure/http/server/answers.zig");
const Call = answers.Call;
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const wire = @import("infrastructure/http/wire.zig").admin;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server.admin_routes";

/// The routes, in `router`; `self` must outlive it.
pub fn register(self: *AdminRoutes, router: *web.Router) !void {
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
        const handler: web.Handler = .{ .context = self, .call = comptime answers.contested(row[2]) };
        try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
    }
}

fn of(context: ?*anyopaque) *AdminRoutes {
    return @ptrCast(@alignCast(context));
}

fn state(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    const now = sessions.nowMs(self.sessions.io);
    return sudo(self, req, @max(ticket.session.sudo_until_ms - now, 0));
}

/// How long the mode still lasts, and when it ends.
fn sudo(self: *AdminRoutes, req: *web.WebRequest, left_ms: i64) !http.Response {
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
fn enter(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    const body = answers.decode(wire.Password, req) orelse return http.Response.init(.bad_request, "");

    const admin = @import("application/admin.zig").sudo;
    if (admin.checkPassword(body.password)) |refusal| return answers.refused(req.arena, refusal, .unprocessable_content);
    const login = ticket.session.login();
    const now = sessions.nowMs(self.sessions.io);
    if (!try self.sessions.attempt(login, now)) return answers.refused(req.arena, admin.wait, .too_many_requests);
    // Until the password is told wrong, whatever fails takes the attempt back.
    var wrong = false;
    errdefer if (!wrong) self.sessions.forgive(login);

    const AccessUseCase = @import("application/access.zig").AccessUseCase;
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

fn leave(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    self.sessions.lower(ticket.token);
    return http.Response.noContent();
}

/// A new code of Criar usuário for the CPF asked, shown only here.
fn signupCode(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const body = answers.decode(wire.CodeRequest, req) orelse return http.Response.init(.bad_request, "");

    const AccessUseCase = @import("application/access.zig").AccessUseCase;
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

fn health(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const report = try self.use_case.report(req.arena);
    return answers.encode(req.arena, .ok, try wire.of(req.arena, report));
}

/// The pause between reloads, kept and then in force; what is no pause is refused, and the one there was stays.
fn reloadPause(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const body = answers.decode(wire.PauseTyped, req) orelse return http.Response.init(.bad_request, "");

    const AccessUseCase = @import("application/access.zig").AccessUseCase;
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

fn recount(context: ?*anyopaque, req: *web.WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    if (try guards.unfit(req.arena, &ticket.session, sessions.nowMs(self.sessions.io))) |refused| return refused;
    const found = self.use_case.recounts.run(req.arena) catch |err| {
        @import("commons/logger.zig").warn(module_name, "totals not recalculated: {t}", .{err});
        return answers.refused(req.arena, @import("application/admin.zig").sudo.recount_failed, .service_unavailable);
    };
    return answers.encode(req.arena, .ok, wire.Recount{ .ledgers = found.ledgers, .fixed = found.fixed });
}
