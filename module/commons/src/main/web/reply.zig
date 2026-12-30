//! Responses with a JSON body, from any Zig value (see `serializer/pipeline.zig` for what can be written).

const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");

/// `value` as the JSON body of an answer with `status`.
pub fn send(arena: Allocator, status: http.Status, value: anytype) !http.Response {
    const json = @import("lang/json.zig");
    var out = http.Response.init(status, try json.write(arena, value, false));
    try out.mediaType(arena, .application_json);
    return out;
}

pub fn ok(arena: Allocator, value: anytype) !http.Response {
    return send(arena, .ok, value);
}

pub fn created(arena: Allocator, value: anytype) !http.Response {
    return send(arena, .created, value);
}
