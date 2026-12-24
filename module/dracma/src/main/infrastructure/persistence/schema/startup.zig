//! What a mode that uses the database does before anything else: opens the connection that claims it (`claim`), kept
//! open while the mode runs, and on it brings the schemas up to date (`migrator`). The user of the configuration is the
//! owner of the database.
const std = @import("std");

const pg = @import("commons/persistence/driver/postgresql.zig");
const claim = @import("infrastructure/persistence/schema/claim.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// The connection that holds the claim: close it when the mode ends, which lets the claim go.
// coverage: off
pub fn prepare(gpa: std.mem.Allocator, io: std.Io, options: pg.Options, kind: claim.Kind) !*pg.Connection {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "database preparing ({t})", .{kind});
    // A migration, or the turn of another process that runs them, takes as long as it takes; a server that vanishes is
    // still noticed by the keepalive of the socket.
    var unhurried = options;
    unhurried.timeouts = options.timeouts.unlimited();
    const connection = try pg.Connection.open(gpa, io, unhurried);
    errdefer connection.close();
    try claim.take(connection, kind);

    const migrator = @import("infrastructure/persistence/schema/migrator.zig");
    _ = try migrator.migrate(gpa, connection);
    try connection.setTimeouts(options.timeouts);
    return connection;
}

/// The claim of a mode, held from when it is first taken to `release`: the standalone mode starts while another
/// `dracma` holds it, and takes it later (Tentar de novo).
pub const Holder = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    options: pg.Options,
    kind: claim.Kind,
    connection: ?*pg.Connection = null,

    /// Takes the claim, and migrates, unless it is held already: false while another `dracma` holds it. Any other
    /// failure (no server, a migration refused) goes up.
    // coverage: off
    pub fn take(self: *Holder) !bool {
        if (self.connection != null) return true;
        self.connection = prepare(self.gpa, self.io, self.options, self.kind) catch |err| switch (err) {
            error.DatabaseInUse => return false,
            else => return err,
        };
        return true;
    }

    // coverage: off
    pub fn release(self: *Holder) void {
        if (self.connection) |held| held.close();
        self.connection = null;
    }
};
