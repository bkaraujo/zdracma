//! PostgreSQL: `PgConnection`, the adapter that opens a `Connection`, a `Pool` of them, and the port `Executor` over one.
//!
//! The interface of `persistence/provider/postgresql/`, whose files are private; the rest of the code reaches it as
//! `postgresql` of `persistence.zig`.
const authentication = @import("persistence/provider/postgresql/authentication.zig");
pub const onThisMachine = authentication.onThisMachine;
const pool = @import("persistence/provider/postgresql/pool.zig");
pub const poolFactory = pool.factory;
const types = @import("persistence/provider/postgresql/types.zig");
pub const Error = types.Error;
pub const Options = types.Options;
pub const PgConnection = types.PgConnection;
pub const PgExecutor = types.PgExecutor;
pub const Pool = types.Pool;
pub const PoolSource = types.PoolSource;
