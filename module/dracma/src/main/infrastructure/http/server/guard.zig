//! The filter that keeps each user of the server to what is its own, before any route runs: the database does not know
//! who asks. What is out of `/api/v1`, or has an empty segment (`//`), answers 404 here: nothing after the guard serves
//! it. Apart from Entrar and Criar usuário, a request needs the token of an open session (else 401). A route under
//! `/api/v1/ledgers/{ledger}` needs the user to be in that ledger (else 404, as a ledger that does not exist) with a
//! role that allows what the route does (else 403). A route under `/api/v1/admin` needs a user of `dracma.admin.cpfs`
//! (else 404, as a route that does not exist) and, apart from entering and leaving the mode (`/admin/sudo`), the
//! administrator mode on (else 403 `admin.sudo.required`). What it found goes to the route as a `Ticket`, in the context
//! of the request; the use case checks the actor again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("commons/protocol/http/message.zig");
const Method = @import("commons/protocol/http/method.zig").Method;
const server = @import("commons/protocol/http/server.zig");
const access = @import("domain/access/access.zig");
const ids = @import("domain/shared/id.zig");
const Backend = @import("infrastructure/http/server/backend.zig").Backend;
const sessions = @import("infrastructure/http/server/sessions.zig");

pub const prefix = "/api/v1";
const ledgers_prefix = prefix ++ "/ledgers/";
pub const admin_prefix = prefix ++ "/admin";
pub const sudo_path = admin_prefix ++ "/sudo";

/// What the guard found, for the route.
pub const Ticket = struct {
    actor: access.Actor,
    session: sessions.Session,
    /// The token of the request, for Sair.
    token: []const u8,
};

/// The ticket the guard left on `request`; null on a public route.
pub fn ticketOf(request: *const message.Request) ?*const Ticket {
    const context = request.context orelse return null;
    return @ptrCast(@alignCast(context));
}

pub const Guard = struct {
    sessions: *sessions.Sessions,
    backend: Backend,

    pub fn filter(self: *Guard) server.Filter {
        return .{ .context = self, .call = run };
    }

    fn run(context: ?*anyopaque, arena: Allocator, request: *message.Request, next: server.Next) anyerror!message.Response {
        const self: *Guard = @ptrCast(@alignCast(context));
        if (!known(request.path)) return message.Response.init(.not_found, "");
        if (public(request.method, request.path)) return next.run(arena, request);
        const token = bearer(request) orelse return message.Response.init(.unauthorized, "");
        const session = self.sessions.find(token, sessions.nowMs(self.sessions.io)) orelse return message.Response.init(.unauthorized, "");
        if (administered(request.path)) {
            if (!session.admin) return message.Response.init(.not_found, "");
            if (!std.mem.eql(u8, request.path, sudo_path)) {
                if (try unfit(arena, &session, sessions.nowMs(self.sessions.io))) |refused| return refused;
            }
        }
        const ticket = try arena.create(Ticket);
        ticket.* = .{ .actor = .{ .user = session.user }, .session = session, .token = try arena.dupe(u8, token) };
        if (ledgerOf(request.path)) |route| {
            const role = try self.backend.roleOf(session.user, route.ledger) orelse return message.Response.init(.not_found, "");
            if (!role.allows(needOf(request.method, route.tail))) return message.Response.init(.forbidden, "");
            ticket.actor.ledger = route.ledger;
            ticket.actor.role = role;
        }
        request.context = ticket;
        return next.run(arena, request);
    }
};

/// Why `session` may not use the administrator mode at `now`; null when it may.
pub fn unfit(arena: Allocator, session: *const sessions.Session, now: i64) !?message.Response {
    if (!session.admin) return message.Response.init(.not_found, "");
    const admin = @import("domain/admin/admin.zig");
    if (admin.active(session.sudo_until_ms, now)) return null;
    const answers = @import("infrastructure/http/server/answers.zig");
    return try answers.refused(arena, admin.required, .forbidden);
}

/// Whether `path` is of the API, as a route is written: under `/api/v1`, with no empty segment.
pub fn known(path: []const u8) bool {
    if (!std.mem.startsWith(u8, path, prefix ++ "/")) return false;
    return std.mem.find(u8, path, "//") == null;
}

/// Only Entrar and Criar usuário need no session.
pub fn public(method: Method, path: []const u8) bool {
    if (method != .post) return false;
    return std.mem.eql(u8, path, prefix ++ "/sessions") or std.mem.eql(u8, path, prefix ++ "/users");
}

/// A route of the administrator mode: `/api/v1/admin` or under it.
pub fn administered(path: []const u8) bool {
    if (!std.mem.startsWith(u8, path, admin_prefix)) return false;
    return path.len == admin_prefix.len or path[admin_prefix.len] == '/';
}

/// The token of `Authorization: Bearer <token>`.
pub fn bearer(request: *const message.Request) ?[]const u8 {
    const value = request.header("authorization") orelse return null;
    const scheme = "bearer ";
    if (value.len <= scheme.len or !std.ascii.eqlIgnoreCase(value[0..scheme.len], scheme)) return null;
    return std.mem.trim(u8, value[scheme.len..], " ");
}

pub const LedgerRoute = struct { ledger: ids.Id, tail: []const u8 };

/// The ledger a path names, and what follows it; null outside `/api/v1/ledgers/{ledger}`, or with no id there.
pub fn ledgerOf(path: []const u8) ?LedgerRoute {
    if (!std.mem.startsWith(u8, path, ledgers_prefix)) return null;
    const rest = path[ledgers_prefix.len..];
    const end = std.mem.findScalar(u8, rest, '/') orelse rest.len;
    return .{ .ledger = ids.parse(rest[0..end]) orelse return null, .tail = rest[end..] };
}

/// What a route of a ledger does, by its method and the path after the ledger: managing (invitations, removing the
/// ledger) is of the owner; renaming writes; leaving reads (the use case asks more to take someone else out).
pub fn needOf(method: Method, tail: []const u8) access.Need {
    if (std.mem.startsWith(u8, tail, "/invitations")) return .manage;
    if (std.mem.startsWith(u8, tail, "/members")) return .read;
    if (tail.len == 0 and method == .delete) return .manage;
    return if (method == .get or method == .head) .read else .write;
}
