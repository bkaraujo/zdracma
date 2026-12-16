//! Responses with a JSON body, from any Zig value (see `serializer/pipeline.zig` for what can be written).

const std = @import("std");
const message = @import("protocol/http/message.zig");
const status_mod = @import("protocol/http/status.zig");

const Allocator = std.mem.Allocator;

/// `value` as the JSON body of an answer with `status`.
pub fn send(arena: Allocator, status: status_mod.Status, value: anytype) !message.Response {
    const json = @import("lang/json.zig");
    var out = message.Response.init(status, try json.write(arena, value, false));
    try out.mediaType(arena, .application_json);
    return out;
}

pub fn ok(arena: Allocator, value: anytype) !message.Response {
    return send(arena, .ok, value);
}

pub fn created(arena: Allocator, value: anytype) !message.Response {
    return send(arena, .created, value);
}
