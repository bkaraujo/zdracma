//! The routes of the administrator mode (Administração), under `/api/v1/admin`, in Protocol Buffers
//! (`infrastructure/http/wire/admin_wire.zig`). The guard lets in only a user of `dracma.admin.cpfs`, and, apart from
//! `/admin/sudo`, only while the mode is on:
//!
//! - `GET /admin/sudo`: how long the mode still lasts (0 when off).
//! - `POST /admin/sudo`: the password typed again enters the mode for `dracma.admin.sudo_ms`. It is checked as Entrar
//!   checks it (the hash read in a short transaction, compared without a connection held), and a wrong one counts
//!   with the wrong ones of Entrar: from `max_failures` in a row the login waits (429).
//! - `DELETE /admin/sudo`: leaves the mode.
//! - `GET /admin/health`: the health of the server, ready to show (`application/admin.zig`). The route checks the
//!   administrator and the mode again, whatever let the request in.
//! - `PUT /admin/reload-pause`: the pause between two reloads (F5) of a session, for everyone, kept in the database over
//!   `dracma.server.session.reload_pause_s`. Another server on the same database takes it when it starts.
//! - `POST /admin/totals`: sums the totals by month of every ledger again (`application/admin/recounts.zig`) and
//!   answers how many were wrong; one that fails is a 503 `admin.totals.failed`.
//! - `POST /admin/signup-codes`: makes the sign-up code of a CPF, told only in this answer.
//!
//! The interface of `server/admin_routes/`, for the rest of `server/`.
const types = @import("infrastructure/http/server/admin_routes/types.zig");
pub const AdminRoutes = types.AdminRoutes;
