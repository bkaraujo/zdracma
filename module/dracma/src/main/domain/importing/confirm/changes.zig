//! What a confirmation is going to write.
//!
//! The interface of `importing/confirm/changes/`, read as `importing.confirm.changes`.
const types = @import("domain/importing/confirm/changes/types.zig");
pub const Changes = types.Changes;
const writing_of = @import("domain/importing/confirm/changes/writing.zig");
pub const apply = writing_of.apply;
