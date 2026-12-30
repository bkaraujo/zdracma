//! The claim of a process on the database. `standalone` takes it alone: while it runs, no other `dracma` uses the
//! database, and it opens only when none does. Each `server` shares it with the other servers. PostgreSQL keeps the claim
//! on the connection that took it (an advisory lock of the session) and lets it go when that connection closes, also when
//! the process dies: the connection that claims stays open while the process runs.
const persistence = @import("commons/persistence.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// How the database is claimed: `exclusive` by a `standalone`, `shared` by each `server`.
pub const Kind = enum { exclusive, shared };

/// Why a claim was not had, besides what the connection itself fails with.
pub const Error = error{
    /// Another `dracma` holds the database: a `standalone`, or a `server` when this is a `standalone`.
    DatabaseInUse,
    /// The server did not answer the claim with a boolean.
    BadRow,
};

/// The key of the claim, the same for every `dracma` on the database.
pub const key = "6874163302";

pub fn statement(kind: Kind) []const u8 {
    return switch (kind) {
        .exclusive => "select pg_try_advisory_lock($1::bigint)",
        .shared => "select pg_try_advisory_lock_shared($1::bigint)",
    };
}

/// What the server answered to the claim.
pub fn granted(cell: ?[]const u8) Error!void {
    const answer = cell orelse return Error.BadRow;
    if (answer.len != 1) return Error.BadRow;
    return switch (answer[0]) {
        't' => {},
        'f' => Error.DatabaseInUse,
        else => Error.BadRow,
    };
}

/// Claims the database on `connection`, which must stay open while the claim is needed.
// coverage: off
pub fn take(connection: *persistence.Connection, kind: Kind) !void {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "claim taking ({t})", .{kind});
    var rows = try connection.query(statement(kind), &.{key});
    defer rows.finish();
    const row = try rows.next() orelse return Error.BadRow;
    // Who asked says it as it needs: a claim that was lost is asked for every second.
    granted(row.get(0)) catch |err| {
        logger.trace(module_name, "claim refused: {t}", .{err});
        return err;
    };
    logger.debug(module_name, "claim taken ({t})", .{kind});
}
