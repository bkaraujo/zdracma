//! What the routes ask of the storage, one transaction per request: `begin` gives the directory of access bound to the
//! actor of the request, which takes a connection of the shared pool and opens the transaction at its first statement;
//! `finish` commits or rolls back and gives the connection back; a commit that fails is an error, so no route answers that
//! it kept what the database did not. The transaction is `repeatable read`: every statement sees the same instant, so a
//! ledger read by many of them is whole, and writing over what someone else changed since is refused (`error.Conflict`).
//! `roleOf` is the one query of the guard. A port, so that the routes are tested over memory; `Postgres` is the one of
//! the server.
//!
//! The interface of `server/backend/`, for the rest of `server/`.
const types = @import("infrastructure/http/server/backend/types.zig");
pub const Backend = types.Backend;
pub const Postgres = types.Postgres;
pub const Unit = types.Unit;
