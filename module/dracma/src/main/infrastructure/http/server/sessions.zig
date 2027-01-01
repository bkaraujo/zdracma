//! The sessions of the users of the server. Entrar opens one: the server answers a random token (256 bits, in hex) that
//! the client sends in `Authorization: Bearer` from then on, and keeps only its SHA-256, so the memory of the server does
//! not hold what opens a session. A session not used for `idle_timeout_ms` ends (`find` and `sweep`); Sair ends it.
//! Wrong passwords for a login, `max_failures` in a row, make that login wait, the wait doubling at each one more, up
//! to 15 minutes; they are forgotten 15 minutes after the wait ends, or at the right password. A password counts as wrong
//! from before it is checked (`attempt`), so many sent at once do not go past the wait; the right one takes it all back
//! (`succeeded`), and one that could not be checked, itself (`forgive`). At most `max_tracked` logins are kept. All under one lock,
//! held only to read or change the tables, never while waiting.
//!
//! The interface of `server/sessions/`, for the rest of `server/`.
const sessions_of = @import("infrastructure/http/server/sessions/sessions.zig");
pub const token_len = sessions_of.token_len;
const types = @import("infrastructure/http/server/sessions/types.zig");
pub const Session = types.Session;
pub const Sessions = types.Sessions;
pub const Settings = types.Settings;
pub const max_wait_ms = types.max_wait_ms;
const waitings = @import("infrastructure/http/server/sessions/waiting.zig");
pub const nowMs = waitings.nowMs;
pub const waitAfter = waitings.waitAfter;
