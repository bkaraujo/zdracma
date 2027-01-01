//! The methods of `Remote`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("commons/protocol/http.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const routes = @import("infrastructure/http/client/remote/routes.zig");
const types = @import("infrastructure/http/client/remote/types.zig");
const Error = types.Error;
const Remote = types.Remote;

pub fn deinit(self: *Remote) void {
    self.forget();
    self.token.deinit(self.gpa);
    self.said.deinit(self.gpa);
}

/// Keeps the token of the session the server opened.
pub fn keep(self: *Remote, token: []const u8) Allocator.Error!void {
    hold(self);
    defer self.guard.unlock();
    wipe(self);
    try self.token.appendSlice(self.gpa, token);
}

/// No session from now on; the token is wiped.
pub fn forget(self: *Remote) void {
    hold(self);
    defer self.guard.unlock();
    wipe(self);
}

pub fn hold(self: *Remote) void {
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
pub fn call(self: *Remote, comptime T: type, arena: Allocator, method: http.Method, path: []const u8, body: anytype) Error!routes.Outcome(T) {
    const protobuf = @import("commons/protobuf.zig");
    const bytes = if (@TypeOf(body) == @TypeOf(null)) "" else try routes.encode(arena, body);
    var fields: std.ArrayList(http.Entry) = .empty;
    try fields.append(arena, .{ .name = "content-type", .value = "application/x-protobuf" });
    if (try bearer(self, arena)) |value| try fields.append(arena, .{ .name = "authorization", .value = value });

    const view_wire = @import("infrastructure/http/wire.zig").view;
    if (self.views.len > 0) try fields.append(arena, .{ .name = view_wire.field, .value = self.views });
    const reply = try self.transport.send(arena, .{ .method = method, .path = path, .headers = fields.items, .body = bytes });
    const code = reply.status.code();
    if (code >= 200 and code < 300) {
        if (T == void) return .{ .done = {} };
        return .{ .done = protobuf.decode(T, arena, reply.body, .{}) catch return routes.failed(path, code) };
    }
    if (code < 400 or code >= 500) return routes.failed(path, code);

    const wire = @import("infrastructure/http/wire.zig").access;
    const refused = protobuf.decode(wire.Refused, arena, reply.body, .{}) catch return routes.failed(path, code);
    if (refused.key.len > 0) {
        return .{ .refused = .{ .status = reply.status, .refusal = try told(self, refused) } };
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
fn told(self: *Remote, refused: @import("infrastructure/http/wire.zig").access.Refused) Allocator.Error!Refusal {
    var refusal = refused.refusal();
    // What a refusal takes: the server sends no more.
    const params = refused.params[0..@min(refused.params.len, refusal.params.len)];
    var size = refused.key.len;
    for (params) |param| size += param.name.len + param.value.len;
    self.said.clearRetainingCapacity();
    // At once: what is already kept must not move.
    try self.said.ensureTotalCapacity(self.gpa, size);
    refusal.key = kept(self, refused.key);
    for (params) |param| refusal = refusal.with(kept(self, param.name), .{ .text = kept(self, param.value) });
    return refusal;
}

/// `text` at the end of `said`, which has room for it.
fn kept(self: *Remote, text: []const u8) []const u8 {
    const start = self.said.items.len;
    self.said.appendSliceAssumeCapacity(text);
    return self.said.items[start..];
}

/// The session ended on the server (it was idle too long, or the server started again).
pub const expired = Refusal.rule("access.session.expired");
/// The server could not handle the call.
pub const failed_refusal = Refusal.rule("server.failed");
/// The role of the user does not allow it.
pub const denied = Refusal.rule("access.denied");
/// The ledger is no more, or the user is not in it any more.
pub const gone = Refusal.rule("access.ledger.gone");
