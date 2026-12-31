//! A new user of `dracma`: a role of PostgreSQL that logs in, member of `dracma_user`, and its row in `app.app_user`, in
//! one transaction. The password never reaches the server: its SCRAM verifier is worked out here and the role keeps only
//! that; the row keeps its argon2id hash, with which the same user signs in on the server mode. Run as the owner of the
//! database, who can create roles.
const std = @import("std");

const NewUser = @import("application/ports/access_directory.zig").NewUser;
const persistence = @import("commons/persistence.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// Why no statement is made for a role; a verifier that would need escaping gives it too.
pub const Error = error{
    /// Not a login `dracma` makes: the 11 digits of a CPF.
    BadLogin,
};

/// Whether `login` is a CPF, its digits only: the name of a role written as it is, with nothing to escape (the rule of
/// `application/access.zig`).
pub fn validLogin(login: []const u8) bool {
    const access = @import("application/access.zig");
    return access.validLogin(login);
}

/// `CREATE ROLE` takes no parameters: the login is checked and the verifier has no quote.
pub fn roleStatement(out: []u8, login: []const u8, verifier: []const u8) ![]const u8 {
    if (!validLogin(login)) return Error.BadLogin;
    if (std.mem.indexOfAny(u8, verifier, "'\\") != null) return Error.BadLogin;
    return std.fmt.bufPrint(out, "create role \"{s}\" login password '{s}' in role dracma_user", .{ login, verifier });
}

// coverage: off
pub fn createUser(gpa: std.mem.Allocator, io: std.Io, connection: *persistence.Connection, user: NewUser) !void {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "user creating", .{});
    var salt: [16]u8 = undefined;
    io.random(&salt);

    const cripto = @import("commons/cripto.zig");
    var kept: [cripto.scram.verifier_max]u8 = undefined;
    const verifier = try cripto.scram.verifier(&kept, user.password, salt, cripto.scram.default_rounds);
    var buffer: [256]u8 = undefined;
    const statement = try roleStatement(&buffer, user.login, verifier);
    const passwords = @import("infrastructure/persistence/server_access_directory.zig");
    var out: [passwords.hash_max]u8 = undefined;
    const hash = try passwords.hashOf(gpa, io, user.password, &out);
    try connection.exec("begin", &.{});
    created(connection, statement, &.{ user.login, user.name, hash }) catch |err| {
        connection.exec("rollback", &.{}) catch {};
        return err;
    };
    try connection.exec("commit", &.{});
}

// coverage: off
fn created(connection: *persistence.Connection, statement: []const u8, row: []const persistence.Param) !void {
    const sql = @import("infrastructure/persistence/server_access_directory.zig").sql;
    try connection.exec(statement, &.{});
    try connection.exec(sql.create_user, row);
}
