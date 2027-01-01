//! Driven port: a ledger shared by the clients of the server, with its version. `load` reads it whole and says its
//! version; `loadPart` reads only what a screen shows, never to be changed nor kept; `keep` keeps what a
//! change did to it, only while the ledger is still at the version the change was made on,
//! and answers the next one. A change made on an older version is `error.Conflict`: someone kept another first.
//!
//! The interface of `ledger/shared/`, for the rest of `ledger` and for `ledger.zig`, which gives it out.
const types = @import("application/ledger/shared/types.zig");
pub const Listed = types.Listed;
pub const Loaded = types.Loaded;
pub const Part = types.Part;
pub const SharedLedger = types.SharedLedger;
