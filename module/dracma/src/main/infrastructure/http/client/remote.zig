//! What the adapters of the client mode share: the server, reached through a `Transport` (the HTTP client of
//! `commons`, or the routes themselves in the tests), the token of the session in `Authorization: Bearer`, and the
//! bodies in Protocol Buffers both ways. A reply the server sent is an `Outcome`; a server that cannot be reached is
//! `error.Unreachable`, anything else that fails on the way is `error.Failed`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const calls = @import("commons/protocol/http/call.zig");
const Method = @import("commons/protocol/http/method.zig").Method;
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.client";

/// Why a call has no answer to give: a refusal of the server is none of these, but an `Outcome`.
pub const Error = error{
    /// The server could not be reached, or stopped answering.
    Unreachable,
    /// The server answered something this client cannot read, or the call could not be made.
    Failed,
    OutOfMemory,
};

/// How a call reaches the server.
pub const Transport = struct {
    context: *anyopaque,
    send_fn: *const fn (*anyopaque, Allocator, calls.Call) Error!calls.Reply,

    pub fn send(self: Transport, arena: Allocator, call: calls.Call) Error!calls.Reply {
        return self.send_fn(self.context, arena, call);
    }
};

/// The transport over the HTTP client of `commons`; valid while `client` is.
pub fn transportOf(client: *@import("commons/protocol/http/client.zig").Client) Transport {
    return .{ .context = client, .send_fn = sendHttp };
}

// coverage: off
fn sendHttp(context: *anyopaque, arena: Allocator, call: calls.Call) Error!calls.Reply {
    const Client = @import("commons/protocol/http/client.zig").Client;
    const client: *Client = @ptrCast(@alignCast(context));
    return client.send(arena, call) catch |err| switch (err) {
        error.Unreachable => error.Unreachable,
        error.OutOfMemory => error.OutOfMemory,
        else => {
            logger.warn(module_name, "call to the server failed: {t}", .{err});
            return error.Failed;
        },
    };
}

/// What the server answered: its status and, when it sent one, the body as a `T`; a refusal comes as `Refused`.
pub fn Outcome(comptime T: type) type {
    const Status = @import("commons/protocol/http/status.zig").Status;
    return union(enum) {
        done: T,
        refused: struct { status: Status, refusal: Refusal },
    };
}

/// The server as the adapters call it, and the session open there. Owns the token and the texts of `said`.
pub const Remote = struct {
    gpa: Allocator,
    transport: Transport,
    /// The token of the open session; empty while none is.
    token: std.ArrayList(u8) = .empty,
    /// The texts of the last refusal of the server (its key and parameters), which outlive the arena of its call until
    /// the next one.
    said: std.ArrayList(u8) = .empty,
    /// The session of another `Remote`, over another connection, which this one calls with; none, its own.
    of: ?*Remote = null,
    /// What the next calls name to the server of what the screens show (`screen_views.zig`); empty, nothing.
    views: []const u8 = "",
    /// Held while the token is written or copied: the two connections are on different threads.
    guard: std.atomic.Mutex = .unlocked,

    pub fn deinit(self: *Remote) void {
        self.forget();
        self.token.deinit(self.gpa);
        self.said.deinit(self.gpa);
    }

    /// Keeps the token of the session the server opened.
    pub fn keep(self: *Remote, token: []const u8) Allocator.Error!void {
        self.hold();
        defer self.guard.unlock();
        self.wipe();
        try self.token.appendSlice(self.gpa, token);
    }

    /// No session from now on; the token is wiped.
    pub fn forget(self: *Remote) void {
        self.hold();
        defer self.guard.unlock();
        self.wipe();
    }

    fn hold(self: *Remote) void {
        // Held only for a copy of the token.
        while (!self.guard.tryLock()) std.atomic.spinLoopHint();
    }

    fn wipe(self: *Remote) void {
        @memset(self.token.items, 0);
        self.token.clearRetainingCapacity();
    }

    /// The `Authorization` of the session, copied; null while there is none.
    fn bearer(self: *Remote, arena: Allocator) Allocator.Error!?[]const u8 {
        const source = self.of orelse self;
        source.hold();
        defer source.guard.unlock();
        if (source.token.items.len == 0) return null;
        return try std.fmt.allocPrint(arena, "Bearer {s}", .{source.token.items});
    }

    /// Calls `path` with `body` (a message of the wire, or null for none) and reads the reply as a `T` (`void` for
    /// none). A status of 2xx is `done`; one of 4xx is `refused`, with the refusal of its body (without one: the session
    /// ended for a 401, `access.denied` for a 403, `access.ledger.gone` for a 404, `server.failed` for any other); anything else is `Failed`.
    // parameters: 6
    pub fn call(self: *Remote, comptime T: type, arena: Allocator, method: Method, path: []const u8, body: anytype) Error!Outcome(T) {
        const protobuf = @import("commons/protobuf.zig");
        const bytes = if (@TypeOf(body) == @TypeOf(null)) "" else try encode(arena, body);
        var fields: std.ArrayList(@import("commons/protocol/http/headers.zig").Entry) = .empty;
        try fields.append(arena, .{ .name = "content-type", .value = "application/x-protobuf" });
        if (try self.bearer(arena)) |value| try fields.append(arena, .{ .name = "authorization", .value = value });

        const view_wire = @import("infrastructure/http/wire/view_wire.zig");
        if (self.views.len > 0) try fields.append(arena, .{ .name = view_wire.field, .value = self.views });
        const reply = try self.transport.send(arena, .{ .method = method, .path = path, .headers = fields.items, .body = bytes });
        const code = reply.status.code();
        if (code >= 200 and code < 300) {
            if (T == void) return .{ .done = {} };
            return .{ .done = protobuf.decode(T, arena, reply.body, .{}) catch return failed(path, code) };
        }
        if (code < 400 or code >= 500) return failed(path, code);

        const wire = @import("infrastructure/http/wire/access_wire.zig");
        const refused = protobuf.decode(wire.Refused, arena, reply.body, .{}) catch return failed(path, code);
        if (refused.key.len > 0) {
            return .{ .refused = .{ .status = reply.status, .refusal = try self.told(refused) } };
        }
        // The guard refuses with no body: no session, a role that does not allow it, or what the user is not in.
        const refusal = switch (code) {
            401 => expired,
            403 => denied,
            404 => gone,
            else => failed_refusal,
        };
        return .{ .refused = .{ .status = reply.status, .refusal = refusal } };
    }

    /// The refusal with its texts kept in `said`.
    fn told(self: *Remote, refused: @import("infrastructure/http/wire/access_wire.zig").Refused) Allocator.Error!Refusal {
        var refusal = refused.refusal();
        // What a refusal takes: the server sends no more.
        const params = refused.params[0..@min(refused.params.len, refusal.params.len)];
        var size = refused.key.len;
        for (params) |param| size += param.name.len + param.value.len;
        self.said.clearRetainingCapacity();
        // At once: what is already kept must not move.
        try self.said.ensureTotalCapacity(self.gpa, size);
        refusal.key = self.kept(refused.key);
        for (params) |param| refusal = refusal.with(self.kept(param.name), .{ .text = self.kept(param.value) });
        return refusal;
    }

    /// `text` at the end of `said`, which has room for it.
    fn kept(self: *Remote, text: []const u8) []const u8 {
        const start = self.said.items.len;
        self.said.appendSliceAssumeCapacity(text);
        return self.said.items[start..];
    }
};

/// The session ended on the server (it was idle too long, or the server started again).
pub const expired = Refusal.rule("access.session.expired");
/// The server cannot be reached: Entrar shows it.
pub const unreachable_refusal = Refusal.rule("server.unreachable");
/// The server could not handle the call.
pub const failed_refusal = Refusal.rule("server.failed");
/// The role of the user does not allow it.
pub const denied = Refusal.rule("access.denied");
/// The ledger is no more, or the user is not in it any more.
pub const gone = Refusal.rule("access.ledger.gone");

fn failed(path: []const u8, code: u16) Error {
    logger.warn(module_name, "unexpected answer {d} to {s}", .{ code, path });
    return error.Failed;
}

// unwraps: 1
fn encode(arena: Allocator, value: anytype) Allocator.Error![]const u8 {
    const protobuf = @import("commons/protobuf.zig");
    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    // Sized by `encodedSize`: it fits.
    protobuf.encode(&out, value) catch unreachable;
    return bytes;
}

/// `/api/v1` and `rest`, with the id in text where `{}` is.
pub fn route(arena: Allocator, comptime rest: []const u8, id: [16]u8) Allocator.Error![]const u8 {
    const ids = @import("domain/shared/id.zig");
    var text: [36]u8 = undefined;
    return std.fmt.allocPrint(arena, "/api/v1" ++ rest, .{ids.text(id, &text)});
}

/// `route` with two ids.
pub fn route2(arena: Allocator, comptime rest: []const u8, first: [16]u8, second: [16]u8) Allocator.Error![]const u8 {
    const ids = @import("domain/shared/id.zig");
    var one: [36]u8 = undefined;
    var two: [36]u8 = undefined;
    return std.fmt.allocPrint(arena, "/api/v1" ++ rest, .{ ids.text(first, &one), ids.text(second, &two) });
}
