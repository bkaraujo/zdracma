//! The journal of a ledger: a header and records of events, only appended, by one window at a time (`claim`).
//!
//! The interface of `persistence/journal/`, read as `persistence.journal`.
const journals = @import("infrastructure/persistence/journal/journal.zig");
pub const claim = journals.claim;
pub const create = journals.create;
pub const file_name = journals.file_name;
pub const header_size = journals.header_size;
pub const lock_name = journals.lock_name;
pub const open = journals.open;
pub const replace = journals.replace;
pub const version = journals.version;
const types = @import("infrastructure/persistence/journal/types.zig");
pub const Error = types.Error;
pub const Journal = types.Journal;
pub const Opened = types.Opened;
