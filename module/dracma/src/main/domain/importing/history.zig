//! How the lines of a name were written before, in all transactions of the ledger.
//!
//! The interface of `importing/history/`, read as `importing.history`.
pub const name_key = @import("domain/importing/history/name_key.zig");
const types = @import("domain/importing/history/types.zig");
pub const Index = types.Index;
pub const Name = types.Name;
pub const Suggestion = types.Suggestion;
