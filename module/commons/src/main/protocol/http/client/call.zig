//! What a client sends (`Call`) and what comes back (`Reply`), the same over HTTP/1.1 and HTTP/2.
const std = @import("std");

const types = @import("protocol/http/client/types.zig");
const Method = @import("protocol/http/message/types.zig").Method;

/// Whether the call says how long its body is: always with a body, and for the methods that expect one.
pub fn sized(self: types.Call) bool {
    return self.body.len > 0 or self.method == .post or self.method == .put or self.method == .patch;
}

pub fn header(self: *const types.Reply, name: []const u8) ?[]const u8 {
    return self.headers.get(name);
}

/// `method` as it goes on the wire, in upper case.
pub fn methodName(method: Method) []const u8 {
    return switch (method) {
        inline else => |known| comptime upper(@tagName(known)),
    };
}

fn upper(comptime name: []const u8) []const u8 {
    comptime {
        var text: [name.len]u8 = undefined;
        for (name, 0..) |char, index| text[index] = std.ascii.toUpper(char);
        const done = text;
        return &done;
    }
}

/// A field the caller may not set: the client writes it, or HTTP/2 forbids it.
pub fn reserved(name: []const u8) bool {
    const names = [_][]const u8{ "host", "content-length", "connection", "keep-alive", "proxy-connection", "transfer-encoding", "upgrade", "te" };
    for (names) |taken| {
        if (std.ascii.eqlIgnoreCase(taken, name)) return true;
    }
    return false;
}
