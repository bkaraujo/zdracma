//! What a mode that uses the database does before anything else: opens the connection that claims it (`claim`), kept
//! open and watched while the mode runs, and on it brings the schemas up to date (`migrator`). The user of the configuration is the
//! owner of the database.
//!
//! The interface of `persistence/schema/startup/`, read as `persistence.startup`.
const startup = @import("infrastructure/persistence/schema/startup/startup.zig");
pub const prepare = startup.prepare;
pub const supported = startup.supported;
pub const watch_ms = startup.watch_ms;
const types = @import("infrastructure/persistence/schema/startup/types.zig");
pub const Holder = types.Holder;
pub const Watch = types.Watch;
