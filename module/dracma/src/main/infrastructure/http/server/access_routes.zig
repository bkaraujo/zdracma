// imports: 15
//! The routes of access, under `/api/v1`, in Protocol Buffers (`infrastructure/http/wire/access_wire.zig`): Entrar and
//! Sair (`/sessions`), Criar usuário (`/users`), the ledgers of the user, its invitations, and the members and
//! invitations of one ledger. Each request is one transaction (`Backend.begin`), committed only when nothing was
//! refused; the use case is made for the request with the actor the guard found. A refusal goes back as `Refused`, with
//! 422 (validation), 409 (rule), 404 (not found) or 401 (Entrar).
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("commons/protocol/http/message.zig");
const Response = message.Response;
const Method = @import("commons/protocol/http/method.zig").Method;
const Status = @import("commons/protocol/http/status.zig").Status;
const WebRequest = @import("commons/web/request.zig").WebRequest;
const Router = @import("commons/web/router.zig").Router;
const AccessUseCase = @import("application/usecases/access_use_case.zig").AccessUseCase;
const access = @import("domain/access/access.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const backends = @import("infrastructure/http/server/backend.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const sessions = @import("infrastructure/http/server/sessions.zig");
const wire = @import("infrastructure/http/wire/access_wire.zig");

pub const AccessRoutes = struct {
    sessions: *sessions.Sessions,
    backend: backends.Backend,
    /// Whether Criar usuário is open (`dracma.server.session.signup`).
    signup: bool = true,

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *AccessRoutes, router: *Router) !void {
        const p = guards.prefix;
        const table = [_]struct { Method, []const u8, Call }{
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
        };
        for (table) |row| {
            const handler: @import("commons/web/route.zig").Handler = .{ .context = self, .call = row[2] };
            try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = *const fn (?*anyopaque, *WebRequest) anyerror!Response;

fn of(context: ?*anyopaque) *AccessRoutes {
    return @ptrCast(@alignCast(context));
}

/// Entrar: the session, or why not. A login with too many wrong passwords waits (429).
fn signIn(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const body = decode(wire.Credentials, req) orelse return Response.init(.bad_request, "");
    var lower: [access.login_max]u8 = undefined;
    const login = std.ascii.lowerString(&lower, access.trimmed(body.login)[0..@min(access.trimmed(body.login).len, lower.len)]);
    const now = sessions.nowMs(self.sessions.io);
    if (self.sessions.waitMs(login, now) > 0) return refused(req.arena, Refusal.rule("access.sign_in.wait"), .too_many_requests);
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.finish(false);
    const outcome = try useCase(unit, null).signIn(body.login, body.password);
    const user = switch (outcome) {
        .done => |user| user,
        .refused => |refusal| {
            const response = try refused(req.arena, refusal, statusOf(refusal, .unauthorized));
            if (refusal.kind != .validation) try self.sessions.failed(login, now);
            unit.finish(false);
            return response;
        },
    };
    const id = unit.signed() orelse return error.NotSignedIn;
    const token = try req.arena.dupe(u8, &try self.sessions.open(.of(id, user, now)));
    errdefer self.sessions.close(token);
    const response = try encode(req.arena, .created, wire.Session{ .token = token, .login = user.login, .name = user.name });
    unit.finish(true);
    self.sessions.succeeded(login);
    return response;
}

/// Sair: the session of the token ends.
fn signOut(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const ticket = guards.ticketOf(req.http) orelse return Response.init(.unauthorized, "");
    self.sessions.close(ticket.token);
    return Response.noContent();
}

fn createUser(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    if (!self.signup) return refused(req.arena, Refusal.rule("access.signup.closed"), .forbidden);
    const body = decode(wire.NewUser, req) orelse return Response.init(.bad_request, "");
    const unit = try self.backend.begin(req.arena, null);
    errdefer unit.finish(false);
    const spec: access.NewUser = .{ .login = body.login, .name = body.name, .password = body.password, .repeat = body.repeat };
    return conclude(req.arena, unit, try useCase(unit, null).createUser(spec), .created);
}

fn ledgers(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    return listed(context, req, wire.Ledger, wire.Ledgers, wire.ledgerOf, AccessUseCase.ledgers);
}

fn invitations(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    return listed(context, req, wire.Invitation, wire.Invitations, wire.invitationOf, AccessUseCase.invitations);
}

fn createLedger(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const body = decode(wire.Name, req) orelse return Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).createLedger(req.arena, body.name), .created);
}

fn answer(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const invitation = idParam(req, "invitation") orelse return Response.init(.not_found, "");
    const body = decode(wire.Answer, req) orelse return Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).answer(invitation, body.accept), .no_content);
}

fn rename(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const ledger = idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const body = decode(wire.Name, req) orelse return Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).rename(ledger, body.name), .no_content);
}

fn removeLedger(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const ledger = idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const body = decode(wire.Removal, req) orelse return Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).removeLedger(ledger, body.name, body.typed), .no_content);
}

fn members(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    return listedIn(context, req, wire.Member, wire.Members, wire.memberOf, AccessUseCase.members);
}

fn pending(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    return listedIn(context, req, wire.Pending, wire.Pendings, wire.pendingOf, AccessUseCase.pending);
}

fn removeMember(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const ledger = idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const member = idParam(req, "user") orelse return Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).removeMember(ledger, member), .no_content);
}

fn invite(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const ledger = idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const body = decode(wire.Invite, req) orelse return Response.init(.bad_request, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return conclude(req.arena, unit, try useCase(unit, ticket).invite(ledger, body.login, body.role.role()), .created);
}

fn revoke(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const invitation = idParam(req, "invitation") orelse return Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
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
fn conclude(arena: Allocator, unit: backends.Unit, refusal: ?Refusal, ok: Status) !Response {
    const response = if (refusal) |found| try refused(arena, found, statusOf(found, .conflict)) else Response.init(ok, "");
    unit.finish(refusal == null);
    return response;
}

/// A list of the user.
// parameters: 6
fn listed(context: ?*anyopaque, req: *WebRequest, comptime W: type, comptime L: type, comptime convert: anytype, comptime read: anytype) !Response {
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    return sent(req.arena, unit, W, L, convert, try read(useCase(unit, ticket), req.arena));
}

/// A list of one ledger: a ledger the actor may not read it in is not found.
// parameters: 6
fn listedIn(context: ?*anyopaque, req: *WebRequest, comptime W: type, comptime L: type, comptime convert: anytype, comptime read: anytype) !Response {
    const ledger = idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const unit, const ticket = try begun(context, req) orelse return Response.init(.unauthorized, "");
    errdefer unit.finish(false);
    const items = read(useCase(unit, ticket), req.arena, ledger) catch |err| switch (err) {
        error.NotFound => {
            unit.finish(false);
            return Response.init(.not_found, "");
        },
        else => return err,
    };
    return sent(req.arena, unit, W, L, convert, items);
}

/// The list encoded; the transaction committed.
// parameters: 6
fn sent(arena: Allocator, unit: backends.Unit, comptime W: type, comptime L: type, comptime convert: anytype, items: anytype) !Response {
    const out = try arena.alloc(W, items.len);
    for (out, items) |*slot, item| slot.* = convert(item);
    const response = try encode(arena, .ok, L{ .items = out });
    unit.finish(true);
    return response;
}

/// The body as a `T`; null when it does not decode.
fn decode(comptime T: type, req: *const WebRequest) ?T {
    const protobuf = @import("commons/protobuf.zig");

    return protobuf.decode(T, req.arena, req.http.body, .{}) catch null;
}

/// `value` as the body, with `status`.
fn encode(arena: Allocator, status: Status, value: anytype) !Response {
    const protobuf = @import("commons/protobuf.zig");

    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    try protobuf.encode(&out, value);
    var response = Response.init(status, bytes);
    try response.mediaType(arena, .application_protobuf);
    return response;
}

fn refused(arena: Allocator, refusal: Refusal, status: Status) !Response {
    return encode(arena, status, wire.Refused.of(refusal));
}

/// The status of a refusal: 422 for a form, 404 for what is not found, `rule` for the rest.
fn statusOf(refusal: Refusal, rule: Status) Status {
    return switch (refusal.kind) {
        .validation => .unprocessable_content,
        .rule => rule,
        .not_found => .not_found,
    };
}

/// The id in the path parameter `name`, which the template of the route always has; null when it is not one.
fn idParam(req: *const WebRequest, name: []const u8) ?ids.Id {
    for (req.params) |param| {
        if (std.mem.eql(u8, param.name, name)) return ids.parse(param.value);
    }
    return null;
}
