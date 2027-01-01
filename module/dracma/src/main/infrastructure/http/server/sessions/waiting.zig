//! The functions of `server/sessions`; the types name the ones that are their methods.
const std = @import("std");

const access = @import("application/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const types = @import("infrastructure/http/server/sessions/types.zig");
const Key = types.Key;
const Session = types.Session;
const max_wait_ms = types.max_wait_ms;

pub fn of(user: Id, signed: access.User, now_ms: i64) Session {
    var made: Session = .{ .user = user, .seen_ms = now_ms, .admin = signed.admin };
    made.login_len = @min(signed.login.len, made.login_bytes.len);
    @memcpy(made.login_bytes[0..made.login_len], signed.login[0..made.login_len]);
    made.name_len = @min(signed.name.len, made.name_bytes.len);
    @memcpy(made.name_bytes[0..made.name_len], signed.name[0..made.name_len]);
    return made;
}

pub fn login(self: *const Session) []const u8 {
    return self.login_bytes[0..self.login_len];
}

pub fn name(self: *const Session) []const u8 {
    return self.name_bytes[0..self.name_len];
}

/// The wait after `count` wrong passwords: none up to `max`, then 1 s doubling, up to `max_wait_ms`.
pub fn waitAfter(count: u32, max: u32) i64 {
    if (count < max) return 0;
    const doublings = @min(count - max, 20);
    return @min(@as(i64, std.time.ms_per_s) << @intCast(doublings), max_wait_ms);
}

pub fn keyOf(token: []const u8) Key {
    var key: Key = undefined;
    std.crypto.hash.sha2.Sha256.hash(token, &key, .{});
    return key;
}

/// Milliseconds of the monotonic clock.
pub fn nowMs(io: std.Io) i64 {
    return @intCast(@divTrunc(std.Io.Clock.awake.now(io).nanoseconds, std.time.ns_per_ms));
}
