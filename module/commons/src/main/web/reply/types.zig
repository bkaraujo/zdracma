//! The type of `web/reply`. The functions are in the other files of the directory; the type names the ones that are its
//! methods.
const http = @import("protocol/http.zig");
const problems = @import("web/reply/problem.zig");

/// One error answer; its title is the reason phrase of the status. Never put personal data in `detail`.
pub const Problem = struct {
    status: http.Status,
    /// What went wrong, for the client's developer.
    detail: ?[]const u8 = null,
    /// A stable identifier the client can switch on (`order.conflict`).
    code: ?[]const u8 = null,

    pub const of = problems.of;
    pub const response = problems.response;
};
