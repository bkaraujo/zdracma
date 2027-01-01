//! The functions of `persistence/server_access_directory`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
/// The cost of the hash: OWASP's for argon2id (19 MiB, two passes).
const hash_params = std.crypto.pwhash.argon2.Params.owasp_2id;

const logger = @import("commons/logger.zig");
const persistence = @import("commons/persistence.zig");
const types = @import("infrastructure/persistence/server_access_directory/types.zig");
const Link = types.Link;
const hash_max = types.hash_max;
const reload_pause_setting = types.reload_pause_setting;
const sql = types.sql;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.server_access_directory";

/// The argon2id hash of `password`, written in `out`.
pub fn hashOf(gpa: Allocator, io: std.Io, password: []const u8, out: *[hash_max]u8) ![]const u8 {
    return std.crypto.pwhash.argon2.strHash(password, .{ .allocator = gpa, .params = hash_params }, out, io);
}

/// Whether `hash` is of `password`; an error when it is no hash.
pub fn matches(gpa: Allocator, io: std.Io, hash: []const u8, password: []const u8) !bool {
    std.crypto.pwhash.argon2.strVerify(hash, password, .{ .allocator = gpa }, io) catch |err| switch (err) {
        error.PasswordVerificationFailed => return false,
        else => return err,
    };
    return true;
}

pub fn acquire(self: Link) !*persistence.Connection {
    return self.acquire_fn(self.context);
}

pub fn release(self: Link) void {
    self.release_fn(self.context);
}

/// The error of the port for what the server refused, or `err` as it is.
// coverage: off
pub fn settled(conn: *persistence.Connection, err: anyerror) anyerror {
    if (err != error.Postgres) return err;

    const rows = @import("infrastructure/persistence/access_rows.zig");
    return rows.refused(conn.lastCode()) orelse {
        logger.warn(module_name, "access refused by the server: {s}", .{conn.lastCode()});
        return err;
    };
}

/// The initial administrator of the server, as the configuration says it when the server starts: with a password, it
/// signs in with it (the row is made the first time); with none, it has no hash and nobody signs in as it.
// coverage: off
pub fn keepInitialAdmin(gpa: Allocator, io: std.Io, conn: *persistence.Connection, password: []const u8) !void {
    const access = @import("application/access.zig");
    if (password.len == 0) {
        try conn.exec(sql.block_user, &.{access.initial_admin_cpf});
        return logger.info(module_name, "initial administrator blocked: no password configured", .{});
    }
    var out: [hash_max]u8 = undefined;
    const hash = try hashOf(gpa, io, password, &out);
    try conn.exec(sql.keep_admin, &.{ access.initial_admin_cpf, hash });
    logger.info(module_name, "initial administrator ready", .{});
}

/// The pause between reloads an administrator kept, in seconds; null when none did, or what is there is no pause.
// coverage: off
pub fn reloadPause(conn: *persistence.Connection) !?u32 {
    var answered = try conn.query(sql.setting, &.{reload_pause_setting});
    defer answered.finish();
    const row = try answered.next() orelse return null;
    return switch (@import("application/access.zig").reload.typed(row.text(0))) {
        .done => |seconds| seconds,
        .refused => null,
    };
}
