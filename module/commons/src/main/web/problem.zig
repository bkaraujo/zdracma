//! The uniform error body of the API: a simplified RFC 9457 `problem` object. Never put personal data in `detail`.

const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("protocol/http/message.zig");
const status_mod = @import("protocol/http/status.zig");

/// One error answer; its title is the reason phrase of the status.
pub const Problem = struct {
    status: status_mod.Status,
    /// What went wrong, for the client's developer.
    detail: ?[]const u8 = null,
    /// A stable identifier the client can switch on (`order.conflict`).
    code: ?[]const u8 = null,

    pub fn of(status: status_mod.Status) Problem {
        return .{ .status = status };
    }

    /// `{"type":"about:blank","title":<reason>,"status":<n>,"detail":..,"code":..}`; absent fields are `null`.
    pub fn response(self: Problem, arena: Allocator) !message.Response {
        const json = @import("lang/json.zig");
        const body = try json.write(arena, .{
            .type = "about:blank",
            .title = self.status.reason(),
            .status = self.status.code(),
            .detail = self.detail,
            .code = self.code,
        }, false);
        var out = message.Response.init(self.status, body);
        try out.mediaType(arena, .application_json);
        return out;
    }
};
