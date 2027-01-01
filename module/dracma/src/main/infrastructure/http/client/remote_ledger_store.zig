//! The store of the ledger chosen in the client mode: the routes of the ledger on the server
//! (`infrastructure/http/server/ledger_routes.zig`). `load` reads the ledger whole and keeps its version; `persist`
//! sends what one change did, made on that version. A ledger that someone else changed since (409) is `error.Changed`,
//! a role that does not write (403) `error.Denied`: the book reads the ledger again and says why. A session that ended
//! (401) is `error.Expired`: the window goes back to Entrar. A server without its claim on the database (423) is
//! `error.Unclaimed`.
//!
//! The interface of `client/remote_ledger_store/`, for the rest of `client/` and for `client.zig`, which gives it out.
const types = @import("infrastructure/http/client/remote_ledger_store/types.zig");
pub const Error = types.Error;
pub const RemoteLedgerStore = types.RemoteLedgerStore;
