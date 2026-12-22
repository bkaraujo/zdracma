// imports: 14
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

pub const LedgerRoutes = struct {
    backend: backends.Backend,
    io: std.Io,
    /// The device the server stamps the events of the changes as.
    device: ids.Id,

    /// The routes, in `router`; `self` must outlive it.
    pub fn register(self: *LedgerRoutes, router: *Router) !void {
        const p = guards.prefix;

        const Method = @import("commons/protocol/http/method.zig").Method;
        const table = [_]struct { Method, []const u8, Call }{
            .{ .get, p ++ "/ledgers/{ledger}/state", state },
            .{ .post, p ++ "/ledgers/{ledger}/changes", change },
        };
        for (table) |row| {
            const handler: @import("commons/web/route.zig").Handler = .{ .context = self, .call = row[2] };
            try router.register(.{ .method = row[0], .template = row[1], .produces = .application_protobuf, .handler = handler });
        }
    }
};

const Call = *const fn (?*anyopaque, *WebRequest) anyerror!Response;

fn of(context: ?*anyopaque) *LedgerRoutes {
    return @ptrCast(@alignCast(context));
}

fn state(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const ledger = answers.idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const actor = (guards.ticketOf(req.http) orelse return Response.init(.unauthorized, "")).actor;
    if (actor.check(ledger, .read)) |refusal| return answers.refused(req.arena, refusal, answers.statusOf(refusal, .forbidden));
    const unit = try self.backend.begin(req.arena, actor);
    errdefer unit.finish(false);
    var loaded = try unit.ledger.load(req.arena, ledger);
    defer loaded.replica.deinit();

    const snapshot = @import("domain/replication/snapshot.zig");
    const payloads = try snapshot.state(req.arena, &loaded.replica);
    const sent = try req.arena.alloc(wire.Payload, payloads.len);
    for (sent, payloads) |*slot, payload| slot.* = try wire.payloadOf(req.arena, payload);
    const response = try answers.encode(req.arena, .ok, wire.State{ .version = loaded.version, .payloads = sent });
    unit.finish(true);
    return response;
}

fn change(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
    const self = of(context);
    const ledger = answers.idParam(req, "ledger") orelse return Response.init(.not_found, "");
    const body = answers.decode(wire.Change, req) orelse return Response.init(.bad_request, "");
    const actor = (guards.ticketOf(req.http) orelse return Response.init(.unauthorized, "")).actor;
    if (actor.check(ledger, .write)) |refusal| return answers.refused(req.arena, refusal, answers.statusOf(refusal, .forbidden));
    const payloads = received(req.arena, body.payloads) catch |err| switch (err) {
        error.Invalid => return answers.refused(req.arena, invalid, .unprocessable_content),
        else => return err,
    };
    const unit = try self.backend.begin(req.arena, actor);
    errdefer unit.finish(false);
    var loaded = try unit.ledger.load(req.arena, ledger);
    defer loaded.replica.deinit();

    const replication = @import("application/usecases/replication_use_case.zig");
    if (try replication.change(self.io, req.arena, &loaded.replica, self.device, payloads)) |refusal| {
        return concluded(unit, try answers.refused(req.arena, refusal, .unprocessable_content), false);
    }
    const version = unit.ledger.keep(req.arena, &loaded.replica, payloads, body.version) catch |err| switch (err) {
        error.Conflict => return concluded(unit, try answers.refused(req.arena, changed, .conflict), false),
        else => return err,
    };
    return concluded(unit, try answers.encode(req.arena, .ok, wire.Kept{ .version = version }), true);
}

const invalid = Refusal.validation("ledger.change.invalid");
const changed = Refusal.rule("ledger.changed");

/// The payloads of the domain; `error.Invalid` for one out of range.
fn received(arena: Allocator, payloads: []const wire.Payload) wire.Error![]const events.Payload {
    const out = try arena.alloc(events.Payload, payloads.len);
    for (out, payloads) |*slot, payload| slot.* = try wire.payloadFrom(arena, payload);
    return out;
}

/// `response`, once the transaction ends: committed when `commit`.
fn concluded(unit: backends.Unit, response: Response, commit: bool) Response {
    unit.finish(commit);
    return response;
}
