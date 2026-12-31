//! The health of a `dracma`, as the screen Administração shows it, after the prototype: what was measured (`Sample`)
//! becomes cards of lines, the requests by minute and the recent warnings (`Report`), ready to show. The server
//! computes it and the screen only shows it (desktop and web alike): every value with 2 decimals, percentages too
//! (49,50%), counts as integers, and a level for what deserves a look (`attention`) or is wrong (`problem`).
//!
//! What is worth a look: the pool with every connection lent, someone waiting for one or one lent for too long; the
//! database not measured; connections or the queue of tasks at 90% or more; answers of 1 s or more at p95 or p99.
//! What is wrong: waits for a connection given up, answers 5xx, the connection of the session closed.
//!
//! The interface of `admin/health/`, read as `admin.health`.
const cards = @import("application/admin/health/cards.zig");
pub const report = cards.report;
const types = @import("application/admin/health/types.zig");
pub const Card = types.Card;
pub const Database = types.Database;
pub const Http = types.Http;
pub const Level = types.Level;
pub const Line = types.Line;
pub const Link = types.Link;
pub const Minute = types.Minute;
pub const Mode = types.Mode;
pub const Notice = types.Notice;
pub const NoticeLevel = types.NoticeLevel;
pub const Pool = types.Pool;
pub const Report = types.Report;
pub const Row = types.Row;
pub const Sample = types.Sample;
pub const Sessions = types.Sessions;
pub const Threads = types.Threads;
pub const Unmeasured = types.Unmeasured;
const values = @import("application/admin/health/values.zig");
pub const decimal = values.decimal;
pub const duration = values.duration;
pub const mebibytes = values.mebibytes;
pub const milliseconds = values.milliseconds;
pub const percent = values.percent;
