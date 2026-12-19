//! What the routes of the API share: the body read and written in Protocol Buffers, a refusal as `Refused` with its
//! status, and the id in a path parameter.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Response = @import("commons/protocol/http/message.zig").Response;
const Status = @import("commons/protocol/http/status.zig").Status;
const WebRequest = @import("commons/web/request.zig").WebRequest;
const ids = @import("domain/shared/id.zig");
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const wire = @import("infrastructure/http/wire/access_wire.zig");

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

pub fn refused(arena: Allocator, refusal: Refusal, status: Status) !Response {
    return encode(arena, status, wire.Refused.of(refusal));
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
