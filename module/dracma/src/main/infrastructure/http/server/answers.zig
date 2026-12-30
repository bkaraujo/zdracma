//! What the routes of the API share: the body read and written in Protocol Buffers, a refusal as `Refused` with its
//! status, and the id in a path parameter.
const std = @import("std");
const Allocator = std.mem.Allocator;

const logger = @import("commons/logger.zig");
const Response = @import("commons/protocol/http/message.zig").Response;
const Status = @import("commons/protocol/http/status.zig").Status;
const WebRequest = @import("commons/web/request.zig").WebRequest;
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server";

/// A route as the router calls it: the context it was registered with (the struct of its routes), then the request.
pub const Call = *const fn (?*anyopaque, *WebRequest) anyerror!Response;

/// `call`, with a change that lost to another one (`error.Conflict`) answered 409 `ledger.changed`: the client reads
/// again and says so. The transaction was rolled back on the way out. Without the database, 503 (`unavailable`).
pub fn contested(comptime call: Call) Call {
    return struct {
        fn run(context: ?*anyopaque, req: *WebRequest) anyerror!Response {
            return call(context, req) catch |err| switch (err) {
                error.Conflict => refused(req.arena, Refusal.rule("ledger.changed"), .conflict),
                else => unavailable(err),
            };
        }
    }.run;
}

/// 503 when `err` says the database cannot be reached now, or has no connection free in time; else `err` again.
pub fn unavailable(err: anyerror) anyerror!Response {
    switch (err) {
        error.CreateFailed, error.Timeout, error.Closed, error.ConnectionLost => {},
        else => return err,
    }
    logger.warn(module_name, "a request went without the database: {t}", .{err});
    return Response.init(.service_unavailable, "");
}

/// The `on_failure` of the server: what failed before the routes, which log and answer their own errors.
pub fn failure(err: anyerror) Response {
    logger.@"error"(module_name, "a request failed before its route: {t}", .{err});
    return Response.init(.internal_server_error, "");
}

/// The body as a `T`; null when it does not decode.
pub fn decode(comptime T: type, req: *const WebRequest) ?T {
    const protobuf = @import("commons/protobuf.zig");

    return protobuf.decode(T, req.arena, req.http.body, .{}) catch null;
}

/// `value` as the body, with `status`.
pub fn encode(arena: Allocator, status: Status, value: anytype) !Response {
    const protobuf = @import("commons/protobuf.zig");

    const bytes = try arena.alloc(u8, protobuf.encodedSize(value));
    var out = std.Io.Writer.fixed(bytes);
    try protobuf.encode(&out, value);
    var response = Response.init(status, bytes);
    try response.mediaType(arena, .application_protobuf);
    return response;
}

/// The refusal with `status`, its parameters written as the message in Portuguese shows them.
pub fn refused(arena: Allocator, refusal: Refusal, status: Status) !Response {
    const i18n = @import("commons/i18n.zig");
    const messages = @import("domain/shared/messages.zig");

    const wire = @import("infrastructure/http/wire/access_wire.zig");
    var answer = wire.Refused.of(refusal);
    const params = try arena.alloc(wire.Param, refusal.count);
    for (params, refusal.names[0..refusal.count], refusal.params[0..refusal.count]) |*slot, name, param| {
        var buffer: [36]u8 = undefined;
        var out: std.Io.Writer.Allocating = .init(arena);
        const arg: i18n.Arg = .{ .name = "v", .value = Refusal.value(param, &buffer) };
        try i18n.fill(&out.writer, messages.portuguese, "{v}", &.{arg});
        slot.* = .{ .name = name, .value = out.written() };
    }
    answer.params = params;
    return encode(arena, status, answer);
}

/// The status of a refusal: 422 for a form, 404 for what is not found, `rule` for the rest.
pub fn statusOf(refusal: Refusal, rule: Status) Status {
    return switch (refusal.kind) {
        .validation => .unprocessable_content,
        .rule => rule,
        .not_found => .not_found,
    };
}

/// The id in the path parameter `name`, which the template of the route always has; null when it is not one.
pub fn idParam(req: *const WebRequest, name: []const u8) ?ids.Id {
    for (req.params) |param| {
        if (std.mem.eql(u8, param.name, name)) return ids.parse(param.value);
    }
    return null;
}
