//! A confirmation under way, so that a later line sees what an earlier one did.
//!
//! The interface of `importing/confirm/pending/`, read as `importing.confirm.pending`.
const types = @import("domain/importing/confirm/pending/types.zig");
pub const Entry = types.Entry;
pub const Pending = types.Pending;
