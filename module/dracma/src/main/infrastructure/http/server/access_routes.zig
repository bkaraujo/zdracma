//! The routes of access, under `/api/v1`, in Protocol Buffers (`infrastructure/http/wire/access_wire.zig`): Entrar and
//! Sair (`/sessions`), Criar usuário (`/users`), the ledgers of the user, its invitations, and the members and
//! invitations of one ledger. Each request is one transaction (`Backend.begin`), committed only when nothing was
//! refused; the use case is made for the request with the actor the guard found. A refusal goes back as `Refused`, with
//! 422 (validation), 409 (rule), 404 (not found) or 401 (Entrar).
//!
//! The interface of `server/access_routes/`, for the rest of `server/`.
const types = @import("infrastructure/http/server/access_routes/types.zig");
pub const AccessRoutes = types.AccessRoutes;
