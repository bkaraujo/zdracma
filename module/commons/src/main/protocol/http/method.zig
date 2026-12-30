//! The request methods the server accepts; anything else is answered 405 without reaching the handler.

const std = @import("std");

/// Named in lower case; on the wire they are in upper case, and `parse` takes no other.
pub const Method = enum {
    get,
    head,
    post,
    put,
    patch,
    delete,
    options,

    pub fn parse(text: []const u8) ?Method {
        for (std.enums.values(Method)) |candidate| {
            if (eqlUpper(text, @tagName(candidate))) return candidate;
        }
        return null;
    }

    /// Whether the response to this method omits the body.
    pub fn headOnly(self: Method) bool {
        return self == .head;
    }
};

/// `text` is `lower` in upper case.
fn eqlUpper(text: []const u8, lower: []const u8) bool {
    if (text.len != lower.len) return false;
    for (text, lower) |a, b| {
        if (a != b - 32) return false;
    }
    return true;
}
