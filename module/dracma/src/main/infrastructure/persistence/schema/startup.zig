//! What a mode that uses the database does before anything else: opens the connection that claims it (`claim`), kept
//! open while the mode runs, and on it brings the schemas up to date (`migrator`). The user of the configuration is the
//! owner of the database.
const std = @import("std");

const pg = @import("commons/persistence/driver/postgresql.zig");
const logger = @import("commons/logger.zig");
const claim = @import("infrastructure/persistence/schema/claim.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// The connection that holds the claim: close it when the mode ends, which lets the claim go.
// coverage: off
pub fn prepare(gpa: std.mem.Allocator, io: std.Io, options: pg.Options, kind: claim.Kind) !*pg.Connection {
    logger.trace(module_name, "database preparing ({t})", .{kind});
    const connection = try pg.Connection.open(gpa, io, options);
    errdefer connection.close();
    try claim.take(connection, kind);

    const migrator = @import("infrastructure/persistence/schema/migrator.zig");
    _ = try migrator.migrate(gpa, connection);
    return connection;
}
