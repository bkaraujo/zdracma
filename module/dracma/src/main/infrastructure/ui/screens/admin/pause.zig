//! Pausa entre recargas of Administração (client mode): the seconds between two F5 of a session, for everyone, and
//! Salvar. The server checks and keeps it; what it refuses goes on a line that is always there.
//!
//! The interface of `screens/admin/pause/`, for the rest of `screens/`.
const pauses = @import("infrastructure/ui/screens/admin/pause/pause.zig");
pub const build = pauses.build;
const types = @import("infrastructure/ui/screens/admin/pause/types.zig");
pub const Pause = types.Pause;
