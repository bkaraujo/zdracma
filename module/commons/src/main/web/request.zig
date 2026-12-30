//! What a route handler receives: the HTTP request, the path parameters of the matched template and the exchange arena.

const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("protocol/http/message.zig");

/// One request on its way to its handler; valid only during the call.
pub const WebRequest = struct {
    http: *message.Request,
    /// Dies when the response is written.
    arena: Allocator,
    params: []const message.Param = &.{},

    /// The decoded value captured by `{name}` in the route template.
    pub fn pathParam(self: *const WebRequest, name: []const u8) ?[]const u8 {
        for (self.params) |param| {
            if (std.mem.eql(u8, param.name, name)) return param.value;
        }
        return null;
    }

    /// The JSON body as a `T` (see `serializer/binding.zig`). The client's `Content-Type` is not consulted.
    /// `error.Syntax` for invalid JSON; an empty body binds like `null`, so it fails with `error.TypeMismatch`
    /// unless `T` is optional. Answer these with a `Problem` 400.
    pub fn body(self: *const WebRequest, comptime T: type) !T {
        const json = @import("lang/json.zig");
        const root = try json.parse(self.arena, self.http.body);

        const document = @import("serializer/document.zig");
        return document.Document.of(root, .wire).as(T, self.arena);
    }
};
