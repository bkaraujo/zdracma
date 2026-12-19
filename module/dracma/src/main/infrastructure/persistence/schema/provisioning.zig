//! A new user of `dracma`: a role of PostgreSQL that logs in, member of `dracma_user`, and its row in `app.app_user`, in
//! one transaction. The password never reaches the server: its SCRAM verifier is worked out here and the role keeps only
//! that. Run as the owner of the database, who can create roles.
const std = @import("std");

const pg = @import("commons/persistence/driver/postgresql.zig");
const scram = @import("commons/cripto/scram.zig");
const logger = @import("commons/logger.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

pub const Error = error{
    /// Not a login `dracma` makes: lowercase letters, digits and `_`, a letter or `_` first, up to 63, and none of the
    /// names PostgreSQL or `dracma` keep.
    BadLogin,
};

pub const insert_statement = "insert into app.app_user (txt_login, txt_name) values ($1, $2)";

/// Whether `login` can be the name of a role written as it is, with nothing to escape.
pub fn validLogin(login: []const u8) bool {
    if (login.len == 0 or login.len > 63) return false;
    if (std.mem.startsWith(u8, login, "pg_") or std.mem.startsWith(u8, login, "dracma_")) return false;
    if (std.ascii.isDigit(login[0])) return false;
    for (login) |byte| {
        if (!std.ascii.isLower(byte) and !std.ascii.isDigit(byte) and byte != '_') return false;
    }
    return true;
}

/// `CREATE ROLE` takes no parameters: the login is checked and the verifier has no quote.
pub fn roleStatement(out: []u8, login: []const u8, verifier: []const u8) ![]const u8 {
    if (!validLogin(login)) return Error.BadLogin;
    if (std.mem.indexOfAny(u8, verifier, "'\\") != null) return Error.BadLogin;
    return std.fmt.bufPrint(out, "create role \"{s}\" login password '{s}' in role dracma_user", .{ login, verifier });
}

// coverage: off
pub fn createUser(connection: *pg.Connection, io: std.Io, login: []const u8, name: []const u8, password: []const u8) !void {
    logger.trace(module_name, "user creating", .{});
    var salt: [16]u8 = undefined;
    io.random(&salt);
    var kept: [scram.verifier_max]u8 = undefined;
    const verifier = try scram.verifier(&kept, password, salt, scram.default_rounds);
    var buffer: [256]u8 = undefined;
    const statement = try roleStatement(&buffer, login, verifier);
    try connection.exec("begin", &.{});
    created(connection, statement, login, name) catch |err| {
        connection.exec("rollback", &.{}) catch {};
        logger.warn(module_name, "user not created: {t}", .{err});
        return err;
    };
    try connection.exec("commit", &.{});
}

// coverage: off
fn created(connection: *pg.Connection, statement: []const u8, login: []const u8, name: []const u8) !void {
    try connection.exec(statement, &.{});
    try connection.exec(insert_statement, &.{ login, name });
}
