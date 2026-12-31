//! Where the settings say the server and the database are.
const std = @import("std");

const persistence = @import("commons/persistence.zig");
const types = @import("config/types.zig");
const Database = types.Database;
const Endpoint = types.Endpoint;
const Error = types.Error;

/// What opens a connection to the database of `self`.
pub fn options(self: Database, password: []const u8) persistence.postgresql.Options {
    return .{
        .host = self.host,
        .port = self.port,
        .database = self.database,
        .user = self.user,
        .password = password,
        .timeouts = .{
            .connect_ms = self.connect_timeout_ms,
            .statement_ms = self.statement_timeout_ms,
            .response_ms = self.response_timeout_ms,
        },
    };
}

/// The host and the port of `api` (`http://host[:port][/]`; 80 without a port); `InvalidSetting` for any other. An IPv6
/// address goes between brackets (`http://[::1]:5000`), which the host answered does not have.
pub fn endpoint(api: []const u8) Error!Endpoint {
    const scheme = "http://";
    if (!std.ascii.startsWithIgnoreCase(api, scheme)) return error.InvalidSetting;
    const rest = std.mem.trimEnd(u8, api[scheme.len..], "/");
    if (std.mem.findScalar(u8, rest, '/') != null) return error.InvalidSetting;
    if (std.mem.startsWith(u8, rest, "[")) {
        const close = std.mem.findScalar(u8, rest, ']') orelse return error.InvalidSetting;
        _ = std.Io.net.Ip6Address.parse(rest[1..close], 0) catch return error.InvalidSetting;
        const after = rest[close + 1 ..];
        if (after.len == 0) return .{ .host = rest[1..close], .port = 80 };
        if (after[0] != ':') return error.InvalidSetting;
        return .{ .host = rest[1..close], .port = try portOf(after[1..]) };
    }
    const colon = std.mem.findScalar(u8, rest, ':') orelse return .{ .host = try host(rest), .port = 80 };
    return .{ .host = try host(rest[0..colon]), .port = try portOf(rest[colon + 1 ..]) };
}

fn portOf(text: []const u8) Error!u16 {
    const port = std.fmt.parseInt(u16, text, 10) catch return error.InvalidSetting;
    return if (port == 0) error.InvalidSetting else port;
}

fn host(text: []const u8) Error![]const u8 {
    if (text.len == 0 or std.mem.findAny(u8, text, " \t@?#") != null) return error.InvalidSetting;
    return text;
}
