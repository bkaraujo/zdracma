//! The routes of one ledger, under `/api/v1/ledgers/{ledger}`, in Protocol Buffers (`http/wire/ledger_wire.zig`):
//! `GET /state` reads the ledger whole, as the payloads that rebuild it, with its version; `POST /changes` applies what
//! one change did (stamped by the server, as its own events) and keeps it, only while the ledger is still at the version
//! the change was made on (`SharedLedger.keep`). A change made on an older version answers 409 (`ledger.changed`): the
//! client reads the ledger again and says so. The guard checked the user and its role; the route checks the actor again.
//!
//! The interface of `server/ledger_routes/`, for the rest of `server/`.
const ledger_routes = @import("infrastructure/http/server/ledger_routes/ledger_routes.zig");
pub const names_max = ledger_routes.names_max;
pub const payloads_max = ledger_routes.payloads_max;
const types = @import("infrastructure/http/server/ledger_routes/types.zig");
pub const LedgerRoutes = types.LedgerRoutes;
