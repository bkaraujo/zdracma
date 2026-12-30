//! The routes of one ledger, under `/api/v1/ledgers/{ledger}`, in Protocol Buffers (`http/wire/ledger_wire.zig`):
//! `GET /state` reads the ledger whole, as the payloads that rebuild it, with its version; `POST /changes` applies what
//! one change did (stamped by the server, as its own events) and keeps it, only while the ledger is still at the version
//! the change was made on (`SharedLedger.keep`). A change made on an older version answers 409 (`ledger.changed`): the
//! client reads the ledger again and says so. The guard checked the user and its role; the route checks the actor again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Response = @import("commons/protocol/http/message.zig").Response;
const WebRequest = @import("commons/web/request.zig").WebRequest;
const Router = @import("commons/web/router.zig").Router;
const events = @import("domain/replication/event.zig");
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const answers = @import("infrastructure/http/server/answers.zig");
const backends = @import("infrastructure/http/server/backend.zig");
const guards = @import("infrastructure/http/server/guard.zig");
const wire = @import("infrastructure/http/wire/ledger_wire.zig");

/// What the two routes share: the context of their handlers.
pub const LedgerRoutes = struct {
    backend: backends.Backend,
    io: std.Io,
    /// The device the server stamps the events of the changes as.
    device: ids.Id,

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *LedgerRoutes, router: *Router) !void {
        const p = guards.prefix;

        const Method = @import("commons/protocol/http/method.zig").Method;
        // The method, the path and the function of each route.
        const table = [_]struct { Method, []const u8, Call }{
            .{ .get, p ++ "/ledgers/{ledger}/state", state },
            .{ .post, p ++ "/ledgers/{ledger}/changes", change },
        };
        inline for (table) |row| {
            const handler: @import("commons/web/route.zig").Handler = .{ .context = self, .call = comptime answers.contested(row[2]) };
            try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = answers.Call;

fn of(context: ?*anyopaque) *LedgerRoutes {
    return @ptrCast(@alignCast(context));
}

fn state(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const ledger = answers.idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const actor = (guards.ticketOf(req.http) orelse return Response.init(.unauthorized, "")).actor;
    if (actor.check(ledger, .read)) |refusal| return answers.refused(req.arena, refusal, answers.statusOf(refusal, .forbidden));
    const unit = try self.backend.begin(req.arena, actor);
    errdefer unit.abandon();
    var loaded = try unit.ledger.load(req.arena, ledger);
    defer loaded.replica.deinit();
    // The connection goes back before the ledger is put in writing.
    try unit.finish(true);

    const snapshot = @import("domain/replication/snapshot.zig");
    const payloads = try snapshot.state(req.arena, &loaded.replica);
    const sent = try req.arena.alloc(wire.Payload, payloads.len);
    for (sent, payloads) |*slot, payload| slot.* = try wire.payloadOf(req.arena, payload);
    return answers.encode(req.arena, .ok, wire.State{ .version = loaded.version, .payloads = sent });
}

fn change(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const ledger = answers.idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const body = answers.decode(wire.Change, req) orelse return Response.init(.bad_request, "");
    const actor = (guards.ticketOf(req.http) orelse return Response.init(.unauthorized, "")).actor;
    if (actor.check(ledger, .write)) |refusal| return answers.refused(req.arena, refusal, answers.statusOf(refusal, .forbidden));
    if (tooMany(body.payloads)) |refusal| return answers.refused(req.arena, refusal, .unprocessable_content);
    const payloads = received(req.arena, body.payloads) catch |err| switch (err) {
        error.Invalid => return answers.refused(req.arena, invalid, .unprocessable_content),
        else => return err,
    };
    const unit = try self.backend.begin(req.arena, actor);
    errdefer unit.abandon();
    var loaded = try unit.ledger.load(req.arena, ledger);
    defer loaded.replica.deinit();
    // Before the rules: what no longer fits a ledger that moved on is no fault of the change.
    if (body.version != loaded.version) return error.Conflict;

    const replication = @import("application/usecases/replication_use_case.zig");
    if (try replication.change(self.io, req.arena, &loaded.replica, self.device, payloads)) |refusal| {
        return concluded(unit, try answers.refused(req.arena, refusal, .unprocessable_content), false);
    }
    loaded.version = try unit.ledger.keep(req.arena, &loaded.replica, payloads, body.version);
    const done: wire.Kept = .{ .version = loaded.version };
    const plain = try concluded(unit, try answers.encode(req.arena, .ok, done), true);

    const views = @import("infrastructure/http/server/kept_views.zig");
    return views.answer(.{ .backend = self.backend, .io = self.io, .device = self.device }, req, &loaded, done, plain);
}

/// The refusal of a change with a payload out of range, answered 422.
const invalid = Refusal.validation("ledger.change.invalid");

/// The most payloads of one change. The largest a client makes is an import: a transaction for each line, and the days of
/// the card, items and rules it brings. The largest statement a person has is of some thousands of lines.
pub const payloads_max = 50_000;

/// The most accounts, projects and groups written by one change: the name of each is compared with those of all the
/// others. A client writes them one at a time.
pub const names_max = 1_000;

fn tooMany(payloads: []const wire.Payload) ?Refusal {
    if (payloads.len > payloads_max) return over(payloads_max);
    var names: usize = 0;
    for (payloads) |payload| {
        switch (payload.change orelse continue) {
            .account_created, .account_changed, .project_saved, .group_saved => names += 1,
            else => {},
        }
    }
    return if (names > names_max) over(names_max) else null;
}

fn over(max: u32) Refusal {
    return Refusal.validation("ledger.change.too_many").with("max", .{ .plain = max });
}

/// The payloads of the domain; `error.Invalid` for one out of range. The sequence of an account is the server's to give:
/// the one that comes is not taken.
fn received(arena: Allocator, payloads: []const wire.Payload) wire.Error![]const events.Payload {
    const out = try arena.alloc(events.Payload, payloads.len);
    for (out, payloads) |*slot, payload| {
        slot.* = try wire.payloadFrom(arena, payload);
        switch (slot.*) {
            .account_created, .account_changed => |*account| account.sequence = 0,
            else => {},
        }
    }
    return out;
}

/// `response`, once the transaction ends: committed when `commit`. A commit that fails is an error, never `response`.
fn concluded(unit: backends.Unit, response: Response, commit: bool) !Response {
    try unit.finish(commit);
    return response;
}
