//! The filter that keeps each user of the server to what is its own, before any route runs: the database does not know
//! who asks. What is out of `/api/v1`, or has an empty segment (`//`), answers 404 here: nothing after the guard serves
//! it. Apart from Entrar and Criar usuário, a request needs the token of an open session (else 401). A route under
//! `/api/v1/ledgers/{ledger}` needs the user to be in that ledger (else 404, as a ledger that does not exist) with a
//! role that allows what the route does (else 403). A route under `/api/v1/admin` needs a user of `dracma.admin.cpfs`
//! (else 404, as a route that does not exist) and, apart from entering and leaving the mode (`/admin/sudo`), the
//! administrator mode on (else 403 `admin.sudo.required`). While the server is without its claim on the database, what
//! writes there answers 423 `storage.unclaimed`; when the database cannot say the role, 503. What it
//! found goes to the route as a `Ticket`, in the context of the request; the use case checks the actor again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("commons/protocol/http/message.zig");
const Method = @import("commons/protocol/http/method.zig").Method;
const server = @import("commons/protocol/http/server.zig");
const access = @import("domain/access/access.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const answers = @import("infrastructure/http/server/answers.zig");
const Backend = @import("infrastructure/http/server/backend.zig").Backend;
const sessions = @import("infrastructure/http/server/sessions.zig");

/// Where the API is: what is out of it answers 404 here.
pub const prefix = "/api/v1";
/// What comes before the id of the ledger in the routes of one ledger.
const ledgers_prefix = prefix ++ "/ledgers/";
/// Where the routes of the administrator mode are.
pub const admin_prefix = prefix ++ "/admin";
/// The `on_failure` of the server.
pub const failure = answers.failure;
/// Entering and leaving the administrator mode: the one route of it that does not need the mode on.
pub const sudo_path = admin_prefix ++ "/sudo";
/// Where a client says it is about to reload (F5) what it shows.
pub const reload_path = prefix ++ "/reloads";
/// The pause between two reloads: a route of the mode that writes in the database.
pub const pause_path = admin_prefix ++ "/reload-pause";
/// The recalculation of the totals: the one route of the mode that writes in the ledgers.
pub const totals_path = admin_prefix ++ "/totals";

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

/// The context of the filter: it borrows the sessions and the backend of the server, and must outlive the filter.
pub const Guard = struct {
    sessions: *sessions.Sessions,
    backend: Backend,
    /// Whether the database is still of the server; none, it always is.
    claim: ?Claim = null,

    /// The claim of the server on the database, asked at each request that writes: false from `held_fn` refuses it.
    pub const Claim = struct {
        context: *const anyopaque,
        held_fn: *const fn (*const anyopaque) bool,
    };

    pub fn filter(self: *Guard) server.Filter {
        return .{ .context = self, .call = run };
    }

    fn run(context: ?*anyopaque, arena: Allocator, request: *message.Request, next: server.Next) anyerror!message.Response {
        const self: *Guard = @ptrCast(@alignCast(context));
        if (!known(request.path)) return message.Response.init(.not_found, "");
        if (public(request.method, request.path)) {
            if (!protobuf(request)) return message.Response.init(.unsupported_media_type, "");
            return self.pass(arena, request, next);
        }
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
            const found = self.backend.roleOf(session.user, route.ledger) catch |err| return answers.unavailable(err);
            const role = found orelse return message.Response.init(.not_found, "");
            if (!role.allows(needOf(request.method, route.tail))) return message.Response.init(.forbidden, "");
            ticket.actor.ledger = route.ledger;
            ticket.actor.role = role;
        }
        request.context = ticket;
        return self.pass(arena, request, next);
    }

    /// On to the routes, but for a write while the database is not claimed.
    fn pass(self: *const Guard, arena: Allocator, request: *message.Request, next: server.Next) anyerror!message.Response {
        if (self.claim) |claim| {
            if (writes(request.method, request.path) and !claim.held_fn(claim.context)) return answers.refused(arena, unclaimed, .locked);
        }
        return next.run(arena, request);
    }
};

/// The refusal of a write while the server is without its claim on the database, answered 423.
const unclaimed = Refusal.rule("storage.unclaimed");

/// Whether a request writes in the database: not the ones that only read (the review of an import too, which sends the file
/// and keeps nothing), nor the ones of the sessions, of the reloads, of the
/// administrator mode (but the pause between reloads and the recalculation of the totals) and of Configuração, which the
/// server keeps in memory or nowhere.
pub fn writes(method: Method, path: []const u8) bool {
    if (method == .get or method == .head) return false;
    if (administered(path)) return std.mem.eql(u8, path, pause_path) or std.mem.eql(u8, path, totals_path);
    if (ledgerOf(path)) |route| if (std.mem.eql(u8, route.tail, "/import/review")) return false;
    for ([_][]const u8{ prefix ++ "/sessions", prefix ++ "/settings", reload_path }) |kept| {
        if (std.mem.eql(u8, path, kept)) return false;
    }
    return true;
}

/// Why `session` may not use the administrator mode at `now`; null when it may.
pub fn unfit(arena: Allocator, session: *const sessions.Session, now: i64) !?message.Response {
    if (!session.admin) return message.Response.init(.not_found, "");
    const admin = @import("domain/admin/admin.zig");
    if (admin.active(session.sudo_until_ms, now)) return null;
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

/// Whether the body says it is Protocol Buffers. The public routes ask for it: a page of another site can only send it
/// after a preflight, which the server does not grant.
pub fn protobuf(request: *const message.Request) bool {
    return request.mediaType() == .application_protobuf;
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

/// A path under a ledger: its id, and `tail`, what follows it, from the slash on (empty for the ledger itself).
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

/// What the body of a file to import may have: the file goes up to 10 MiB (`importing/reader.zig`), in Protocol Buffers.
pub const large_body = 12 * 1024 * 1024;

/// The limit of the body of the routes that take more than the default: those of the import, which carry the file of the
/// bank, and the changes of a client, which carry every line imported.
pub fn bodyOf(method: []const u8, path: []const u8) ?usize {
    if (!std.mem.eql(u8, method, "POST")) return null;
    const route = ledgerOf(path) orelse return null;
    for ([_][]const u8{ "/import/review", "/import/confirm", "/changes" }) |tail| {
        if (std.mem.eql(u8, route.tail, tail)) return large_body;
    }
    return null;
}
