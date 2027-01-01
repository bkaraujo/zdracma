//! The routes of the screens the server computes, under `/api/v1/ledgers/{ledger}`, in Protocol Buffers
//! (`http/wire/screen_wire.zig`, `report_wire.zig`): what Extrato, Parcelamentos, Plano de contas, Projetos, Orçamento,
//! Início, Evolução and Patrimônio show comes ready, so
//! that a client only draws it; and what they write (Lançar, Excluir, accounts, projects, the budget) goes through the use
//! case of changes, as the desktop's. The reads take what they show in the query:
//! `year`, `month`, `search`, and for the Extrato `show` (`realized`, `planned`, else both) and `accounts` (the ids
//! checked, by commas; none for those of their type). What depends on today takes `day`, the one of the browser (days since
//! 1970-01-01): the server's clock is in another time zone. A write keeps only on the version it read (`SharedLedger.keep`):
//! another change kept in between answers 409 (`ledger.changed`).
//!
//! The interface of `server/screen_routes/`, for the rest of `server/`.
const screen_routes = @import("infrastructure/http/server/screen_routes/screen_routes.zig");
pub const table = screen_routes.table;
const types = @import("infrastructure/http/server/screen_routes/types.zig");
pub const ScreenRoutes = types.ScreenRoutes;
