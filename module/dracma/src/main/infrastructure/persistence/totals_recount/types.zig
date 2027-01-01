//! The types of `persistence/totals_recount`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const persistence = @import("commons/persistence.zig");
const Directory = @import("infrastructure/persistence/postgres_access_directory.zig").PostgresAccessDirectory;
const session_totals = @import("infrastructure/persistence/totals_recount/session_totals.zig");
const totals_recount = @import("infrastructure/persistence/totals_recount/totals_recount.zig");

/// The server: every ledger, each on a connection of the pool given back before the next.
pub const ServerTotals = struct {
    pool: *persistence.postgresql.Pool,

    pub const keeper = totals_recount.keeper;
};

/// The standalone mode: on the session of the user, so the policies say which ledgers.
pub const SessionTotals = struct {
    directory: *Directory,

    pub const keeper = session_totals.keeper;
};
