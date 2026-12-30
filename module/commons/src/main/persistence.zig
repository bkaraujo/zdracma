//! Databases: the port `Connection`, with its `Rows`, and the `Repository` of a table over the port `Executor`, which know no
//! database; and the providers, each a namespace: `postgresql` has the adapter `PgConnection`, which opens a `Connection`,
//! and the `Pool`. See `persistence/AGENTS.md`.
//!
//! This file is the public API; the files of `persistence/` are private, and the build refuses them to the rest of the
//! code (`layer`).
const driver = @import("persistence/driver/types.zig");
pub const Connection = driver.Connection;
pub const Param = driver.Param;
pub const Row = driver.Row;
pub const Rows = driver.Rows;
pub const Timeouts = driver.Timeouts;
pub const Transaction = driver.Transaction;
pub const postgresql = @import("persistence/provider/postgresql.zig");
const repository = @import("persistence/repository/types.zig");
pub const Cell = repository.Cell;
pub const Cursor = repository.Cursor;
pub const Executor = repository.Executor;
pub const Repository = repository.Repository;
pub const Sql = repository.Sql;
pub const Table = repository.Table;
