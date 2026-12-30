//! The methods of `Request`: what a handler reads of it. Everything a request holds lives in the arena of its exchange.
const std = @import("std");

const types = @import("protocol/http/message/types.zig");
const Request = types.Request;

pub fn header(self: *const Request, name: []const u8) ?[]const u8 {
    return self.headers.get(name);
}

/// The decoded query parameter; a repeated one yields the last.
pub fn parameter(self: *const Request, name: []const u8) ?[]const u8 {
    var found: ?[]const u8 = null;
    for (self.query) |param| {
        if (std.mem.eql(u8, param.name, name)) found = param.value;
    }
    return found;
}

pub fn cookie(self: *const Request, name: []const u8) ?[]const u8 {
    const cookies = @import("protocol/http/message/cookie.zig");
    return cookies.find(self.headers.get("cookie") orelse return null, name);
}

pub fn mediaType(self: *const Request) ?types.MediaType {
    return types.MediaType.fromContentType(self.headers.get("content-type") orelse return null);
}
