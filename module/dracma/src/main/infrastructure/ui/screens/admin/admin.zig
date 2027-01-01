//! Administração, after the prototype: the health of the server (or of this computer, in the standalone mode), for an
//! administrator in the administrator mode, a kind of sudo. Opening it asks the password again (Confirme sua senha);
//! the mode then lasts its time, never renewed by use, with a warning at the top and Sair do modo administrador. The
//! screen shows what the facade answers, ready: cards of lines, the requests by minute (server only) and the recent
//! warnings, filtered by level from a list with a live filter. It reads the health again every 5 s, and on Atualizar.
//! Out of the mode, a card says why and offers Confirmar senha. All that is the tab Saúde; the other is Manutenção
//! (`maintenance.zig`).
//!
//! The interface of `screens/admin/admin/`, read as `screens.admin`.
const admin = @import("infrastructure/ui/screens/admin/admin/admin.zig");
pub const build = admin.build;
pub const matches = admin.matches;
pub const overlays = admin.overlays;
pub const remaining = admin.remaining;
const types = @import("infrastructure/ui/screens/admin/admin/types.zig");
pub const Administration = types.Administration;
pub const Phase = types.Phase;
pub const refresh_ms = types.refresh_ms;
