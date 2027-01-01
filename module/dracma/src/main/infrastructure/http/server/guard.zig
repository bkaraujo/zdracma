//! The filter that keeps each user of the server to what is its own, before any route runs: the database does not know
//! who asks. What is out of `/api/v1`, or has an empty segment (`//`), answers 404 here: nothing after the guard serves
//! it. Apart from Entrar and Criar usuário, a request needs the token of an open session (else 401). A route under
//! `/api/v1/ledgers/{ledger}` needs the user to be in that ledger (else 404, as a ledger that does not exist) with a
//! role that allows what the route does (else 403). A route under `/api/v1/admin` needs a user of `dracma.admin.cpfs`
//! (else 404, as a route that does not exist) and, apart from entering and leaving the mode (`/admin/sudo`), the
//! administrator mode on (else 403 `admin.sudo.required`). While the server is without its claim on the database, what
//! writes there answers 423 `storage.unclaimed`; when the database cannot say the role, 503. What it
//! found goes to the route as a `Ticket`, in the context of the request; the use case checks the actor again.
//!
//! The interface of `server/guard/`, for the rest of `server/`.
const answers = @import("infrastructure/http/server/answers.zig");
/// The `on_failure` of the server.
pub const failure = answers.failure;
const guard = @import("infrastructure/http/server/guard/guard.zig");
pub const admin_prefix = guard.admin_prefix;
pub const administered = guard.administered;
pub const bearer = guard.bearer;
pub const bodyOf = guard.bodyOf;
pub const known = guard.known;
pub const large_body = guard.large_body;
pub const ledgerOf = guard.ledgerOf;
pub const needOf = guard.needOf;
pub const pause_path = guard.pause_path;
pub const prefix = guard.prefix;
pub const protobuf = guard.protobuf;
pub const public = guard.public;
pub const reload_path = guard.reload_path;
pub const sudo_path = guard.sudo_path;
pub const ticketOf = guard.ticketOf;
pub const totals_path = guard.totals_path;
pub const unfit = guard.unfit;
pub const writes = guard.writes;
const types = @import("infrastructure/http/server/guard/types.zig");
pub const Guard = types.Guard;
pub const LedgerRoute = types.LedgerRoute;
pub const Ticket = types.Ticket;
