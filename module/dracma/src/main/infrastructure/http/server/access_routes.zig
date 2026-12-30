// imports: 17
//! The routes of access, under `/api/v1`, in Protocol Buffers (`infrastructure/http/wire/access_wire.zig`): Entrar and
//! Sair (`/sessions`), Criar usuário (`/users`), the ledgers of the user, its invitations, and the members and
//! invitations of one ledger. Each request is one transaction (`Backend.begin`), committed only when nothing was
//! refused; the use case is made for the request with the actor the guard found. A refusal goes back as `Refused`, with
//! 422 (validation), 409 (rule), 404 (not found) or 401 (Entrar).
const std = @import("std");
const Allocator = std.mem.Allocator;

const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
const http = @import("commons/protocol/http.zig");
const WebRequest = @import("commons/web/request.zig").WebRequest;
const Router = @import("commons/web/router.zig").Router;
const access = @import("domain/access/access.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const answers = @import("infrastructure/http/server/answers.zig");
const decode = answers.decode;
const encode = answers.encode;
const idParam = answers.idParam;
const refused = answers.refused;
const statusOf = answers.statusOf;
const backends = @import("infrastructure/http/server/backend.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const wire = @import("infrastructure/http/wire/access_wire.zig");

/// What the routes of access work with. Each handler gets it back as its context.
pub const AccessRoutes = struct {
    sessions: *sessions.Sessions,
    backend: backends.Backend,
    /// Whether Criar usuário is open (`dracma.server.session.signup`).
    signup: bool = true,
    /// Who may enter the administrator mode (`dracma.admin.cpfs`): Entrar tells the client.
    admins: []const []const u8 = &.{},

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *AccessRoutes, router: *Router) !void {
        const p = guards.prefix;

        // The method, the path and the handler of each route.
        const table = [_]struct { http.Method, []const u8, Call }{
            .{ .post, p ++ "/sessions", signIn },
            .{ .delete, p ++ "/sessions", signOut },
            .{ .post, p ++ "/users", createUser },
            .{ .get, p ++ "/ledgers", ledgers },
            .{ .post, p ++ "/ledgers", createLedger },
            .{ .get, p ++ "/invitations", invitations },
            .{ .post, p ++ "/invitations/{invitation}", answer },
            .{ .patch, p ++ "/ledgers/{ledger}", rename },
            .{ .delete, p ++ "/ledgers/{ledger}", removeLedger },
            .{ .get, p ++ "/ledgers/{ledger}/members", members },
            .{ .delete, p ++ "/ledgers/{ledger}/members/{user}", removeMember },
            .{ .get, p ++ "/ledgers/{ledger}/invitations", pending },
            .{ .post, p ++ "/ledgers/{ledger}/invitations", invite },
            .{ .delete, p ++ "/ledgers/{ledger}/invitations/{invitation}", revoke },
            .{ .get, p ++ "/settings", settings },
            .{ .post, p ++ "/settings", keepSettings },
            .{ .post, guards.reload_path, reload },
        };
        inline for (table) |row| {
            const handler: @import("commons/web/route.zig").Handler = .{ .context = self, .call = comptime answers.contested(row[2]) };
            try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = answers.Call;

fn of(context: ?*anyopaque) *AccessRoutes {
    return @ptrCast(@alignCast(context));
}

/// Entrar: the session, or why not. A CPF with too many wrong passwords waits (429); the waits are kept by its digits,
/// with its dots and dash or without them. What is no CPF has no password to check: it is refused and never counted.
fn signIn(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const body = decode(wire.Credentials, req) orelse return http.Response.init(.bad_request, "");
    var digits: [access.cpf_len]u8 = undefined;
    const login = switch (AccessUseCase.signingIn(&digits, body.login, body.password)) {
        .done => |cpf| cpf,
        .refused => |refusal| return refused(req.arena, refusal, statusOf(refusal, .unauthorized)),
    };
    const now = sessions.nowMs(self.sessions.io);
    if (!try self.sessions.attempt(login, now)) return refused(req.arena, Refusal.rule("access.sign_in.wait"), .too_many_requests);
    // Until the password is told wrong, whatever fails takes the attempt back.
    var wrong = false;
    errdefer if (!wrong) self.sessions.forgive(login);
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.abandon();
    const outcome = try useCase(unit, null).signIn(body.login, body.password);
    var user = switch (outcome) {
        .done => |user| user,
        .refused => |refusal| {
            wrong = true;
            const response = try refused(req.arena, refusal, statusOf(refusal, .unauthorized));
            try unit.finish(false);
            return response;
        },
    };
    const id = unit.signed() orelse return error.NotSignedIn;
    user.admin = @import("domain/admin/admin.zig").allowed(self.admins, user.login);
    const token = try req.arena.dupe(u8, &try self.sessions.open(.of(id, user, now)));
    errdefer self.sessions.close(token);
    const session: wire.Session = .{ .token = token, .login = user.shown.text(), .name = user.name, .admin = user.admin };
    const response = try encode(req.arena, .created, session);
    try unit.finish(true);
    self.sessions.succeeded(login);
    return response;
}

/// Sair: the session of the token ends.
fn signOut(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    self.sessions.close(ticket.token);
    return http.Response.noContent();
}

fn createUser(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    if (!self.signup) return refused(req.arena, Refusal.rule("access.signup.closed"), .forbidden);
    const body = decode(wire.NewUser, req) orelse return http.Response.init(.bad_request, "");
    const spec: access.NewUser = .{
        .login = body.login,
        .name = body.name,
        .password = body.password,
        .repeat = body.repeat,
        .code = body.code,
    };
    // Codes tried in a row for a CPF wait as wrong passwords do.
    var digits: [access.cpf_len]u8 = undefined;
    const cpf = access.validCpfText(&digits, body.login);
    const now = sessions.nowMs(self.sessions.io);
    if (cpf) |one| if (!try self.sessions.attempt(one, now)) {
        return refused(req.arena, Refusal.rule("access.sign_in.wait"), .too_many_requests);
    };
    var wrong = false;
    defer if (cpf) |one| if (!wrong) self.sessions.forgive(one);
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.abandon();
    var use_case = useCase(unit, null);
    use_case.code_required = true;
    const refusal = try use_case.createUser(spec);
    if (refusal) |why| wrong = std.mem.eql(u8, why.key, "access.code.invalid");
    return conclude(req.arena, unit, refusal, .created);
}

fn ledgers(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    return listed(context, req, wire.Ledger, wire.Ledgers, wire.ledgerOf, AccessUseCase.ledgers);
}

/// F5: whether the session may reload now what it shows, or how long it waits (429). Only memory is touched, so that who
/// insists costs no connection of the database.
fn reload(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return http.Response.init(.unauthorized, "");
    const left = self.sessions.reload(ticket.token, sessions.nowMs(self.sessions.io));
    if (left == 0) return http.Response.noContent();
    return refused(req.arena, @import("domain/access/reload.zig").wait(left), .too_many_requests);
}

/// The preferences the user set, read once it signs in.
fn settings(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const unit, _ = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    const found = try preferencesOf(unit).load(req.arena);
    const response = try encode(req.arena, .ok, try wire.settingsOf(req.arena, found));
    try unit.finish(true);
    return response;
}

/// Configuração and the theme: the preferences as typed, checked and kept with the account of the user, and given back as
/// they are kept. All of them, or none: the first one refused is said.
fn keepSettings(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const body = decode(wire.Settings, req) orelse return http.Response.init(.bad_request, "");
    const unit, _ = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    const outcome = try preferencesOf(unit).keep(req.arena, try wire.settingsFrom(req.arena, body));
    const response = switch (outcome) {
        .done => |kept| try encode(req.arena, .ok, try wire.settingsOf(req.arena, kept)),
        .refused => |refusal| try refused(req.arena, refusal, statusOf(refusal, .conflict)),
    };
    try unit.finish(outcome == .done);
    return response;
}

fn preferencesOf(unit: backends.Unit) @import("application/usecases/preferences_use_case.zig").AccountPreferencesUseCase {
    return .{ .store = unit.directory.settings };
}

fn invitations(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    return listed(context, req, wire.Invitation, wire.Invitations, wire.invitationOf, AccessUseCase.invitations);
}

fn createLedger(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const body = decode(wire.Name, req) orelse return http.Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).createLedger(req.arena, body.name), .created);
}

fn answer(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const invitation = idParam(req, "invitation") orelse return http.Response.init(.not_found, "");
    const body = decode(wire.Answer, req) orelse return http.Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).answer(invitation, body.accept), .no_content);
}

fn rename(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const ledger = idParam(req, "ledger") orelse return http.Response.init(.not_found, "");
    const body = decode(wire.Name, req) orelse return http.Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).rename(req.arena, ledger, body.name), .no_content);
}

fn removeLedger(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const ledger = idParam(req, "ledger") orelse return http.Response.init(.not_found, "");
    const body = decode(wire.Removal, req) orelse return http.Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).removeLedger(req.arena, ledger, body.typed), .no_content);
}

fn members(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    return listedIn(context, req, wire.Member, wire.Members, wire.memberOf, AccessUseCase.members);
}

fn pending(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    return listedIn(context, req, wire.Pending, wire.Pendings, wire.pendingOf, AccessUseCase.pending);
}

fn removeMember(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const ledger = idParam(req, "ledger") orelse return http.Response.init(.not_found, "");
    const member = idParam(req, "user") orelse return http.Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).removeMember(ledger, member), .no_content);
}

fn invite(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const ledger = idParam(req, "ledger") orelse return http.Response.init(.not_found, "");
    const body = decode(wire.Invite, req) orelse return http.Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).invite(ledger, body.login, body.role.role()), .created);
}

fn revoke(context: ?*anyopaque, req: *WebRequest) anyerror!http.Response {
    const invitation = idParam(req, "invitation") orelse return http.Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return conclude(req.arena, unit, try useCase(unit, ticket).revoke(invitation), .no_content);
}

/// The transaction of a request of a user, and its ticket; null without one (never past the guard).
fn begun(context: ?*anyopaque, req: *WebRequest) !?struct { backends.Unit, *const guards.Ticket } {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return null;
    return .{ try self.backend.begin(req.arena, ticket.actor), ticket };
}

fn useCase(unit: backends.Unit, ticket: ?*const guards.Ticket) AccessUseCase {
    return .{ .directory = unit.directory, .actor = if (ticket) |found| found.actor else null };
}

/// Commits when nothing was refused, and answers `ok` or the refusal.
fn conclude(arena: Allocator, unit: backends.Unit, refusal: ?Refusal, ok: http.Status) !http.Response {
    const response = if (refusal) |found| try refused(arena, found, statusOf(found, .conflict)) else http.Response.init(ok, "");
    try unit.finish(refusal == null);
    return response;
}

/// A list of the user.
// parameters: 6
fn listed(
    context: ?*anyopaque,
    req: *WebRequest,
    comptime W: type,
    comptime L: type,
    comptime convert: anytype,
    comptime read: anytype,
) !http.Response {
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    return sent(req.arena, unit, W, L, convert, try read(useCase(unit, ticket), req.arena));
}

/// A list of one ledger: a ledger the actor may not read it in is not found.
// parameters: 6
fn listedIn(
    context: ?*anyopaque,
    req: *WebRequest,
    comptime W: type,
    comptime L: type,
    comptime convert: anytype,
    comptime read: anytype,
) !http.Response {
    const ledger = idParam(req, "ledger") orelse return http.Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return http.Response.init(.unauthorized, "");
    errdefer unit.abandon();
    const items = read(useCase(unit, ticket), req.arena, ledger) catch |err| switch (err) {
        error.NotFound => {
            try unit.finish(false);
            return http.Response.init(.not_found, "");
        },
        else => return err,
    };
    return sent(req.arena, unit, W, L, convert, items);
}

/// The list encoded; the transaction committed.
// parameters: 6
fn sent(arena: Allocator, unit: backends.Unit, comptime W: type, comptime L: type, comptime convert: anytype, items: anytype) !http.Response {
    const out = try arena.alloc(W, items.len);
    for (out, items) |*slot, item| slot.* = convert(item);
    const response = try encode(arena, .ok, L{ .items = out });
    try unit.finish(true);
    return response;
}
