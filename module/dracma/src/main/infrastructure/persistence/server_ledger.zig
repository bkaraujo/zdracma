//! Adapter of the port `SharedLedger` for the server mode, on the connection of the transaction of the request (`Link`
//! of `server_access_directory.zig`): the guard of the route already checked the user, and the SQL takes it too: only
//! a member reads the ledger, only an owner or editor keeps it. The ledger is read and kept as the standalone does (`finance_reading`,
//! `finance_writing`), by its id; keeping first moves its version one up only while it is still the one the change was
//! made on, which holds the row of the ledger until the transaction ends, so two changes of one ledger never cross. The
//! transaction is `repeatable read` (`backend.zig`): the version and the many selects of the ledger see one instant, and
//! a change kept by someone else since then is a `Conflict` too.
//!
//! The interface of `persistence/server_ledger/`, for the rest of `persistence/` and for `persistence.zig`, which gives
//! it out.
const server_ledger = @import("infrastructure/persistence/server_ledger/server_ledger.zig");
pub const sql = server_ledger.sql;
const types = @import("infrastructure/persistence/server_ledger/types.zig");
pub const ServerLedger = types.ServerLedger;
