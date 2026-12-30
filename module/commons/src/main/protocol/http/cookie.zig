//! `Set-Cookie`: what the server sends to set or clear a cookie.

const std = @import("std");

/// When the browser sends the cookie on requests that come from another site.
pub const SameSite = enum { strict, lax, none };

/// One `Set-Cookie` field, by default as strict as a session cookie. It only borrows its slices.
pub const Cookie = struct {
    name: []const u8,
    value: []const u8,
    path: []const u8 = "/",
    /// Seconds the browser keeps it; null leaves `Max-Age` out, 0 drops it.
    max_age: ?i64 = null,
    http_only: bool = true,
    secure: bool = true,
    same_site: ?SameSite = .strict,

    /// A session cookie: `HttpOnly; Secure; SameSite=Strict; Path=/`, no `Max-Age` (needs HTTPS).
    pub fn session(name: []const u8, value: []const u8) Cookie {
        return .{ .name = name, .value = value };
    }

    /// Tells the browser to drop the cookie.
    pub fn expired(name: []const u8) Cookie {
        return .{ .name = name, .value = "", .max_age = 0 };
    }

    /// Writes the header value; refuses CR, LF and `;` in name, value and path.
    pub fn render(self: Cookie, w: *std.Io.Writer) !void {
        if (self.name.len == 0 or !clean(self.name) or !clean(self.value) or !clean(self.path)) return error.InvalidCookie;
        try w.print("{s}={s}; Path={s}", .{ self.name, self.value, self.path });
        if (self.max_age) |seconds| try w.print("; Max-Age={d}", .{seconds});
        if (self.http_only) try w.writeAll("; HttpOnly");
        if (self.secure) try w.writeAll("; Secure");
        if (self.same_site) |site| try w.print("; SameSite={s}", .{@as([]const u8, switch (site) {
            .strict => "Strict",
            .lax => "Lax",
            .none => "None",
        })});
    }
};

fn clean(text: []const u8) bool {
    return std.mem.findAny(u8, text, "\r\n;") == null;
}

/// The value of cookie `name` in a request `Cookie` header (`a=1; b=2`), or null.
pub fn find(header: []const u8, name: []const u8) ?[]const u8 {
    var pairs = std.mem.tokenizeScalar(u8, header, ';');
    while (pairs.next()) |pair| {
        const trimmed = std.mem.trim(u8, pair, " \t");
        const split = std.mem.findScalar(u8, trimmed, '=') orelse continue;
        if (std.mem.eql(u8, trimmed[0..split], name)) return trimmed[split + 1 ..];
    }
    return null;
}
