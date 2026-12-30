//! The functions of `Problem`, the uniform error body of the API: a simplified RFC 9457 `problem` object.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const types = @import("web/reply/types.zig");

pub fn of(status: http.Status) types.Problem {
    return .{ .status = status };
}

/// `{"type":"about:blank","title":<reason>,"status":<n>,"detail":..,"code":..}`; absent fields are `null`.
pub fn response(self: types.Problem, arena: Allocator) !http.Response {
    const json = @import("lang/json.zig");
    const body = try json.write(arena, .{
        .type = "about:blank",
        .title = self.status.reason(),
        .status = self.status.code(),
        .detail = self.detail,
        .code = self.code,
    }, false);
    var out = http.Response.init(self.status, body);
    try out.mediaType(arena, .application_json);
    return out;
}
