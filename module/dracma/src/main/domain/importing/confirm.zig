//! Writing the lines chosen of a document: all or none.
//!
//! The interface of `importing/confirm/`, read as `importing.confirm`.
pub const changes = @import("domain/importing/confirm/changes.zig");
pub const given_back = @import("domain/importing/confirm/given_back.zig");
pub const new_line = @import("domain/importing/confirm/new_line.zig");
pub const pending = @import("domain/importing/confirm/pending.zig");
const types = @import("domain/importing/confirm/types.zig");
pub const LineRefusal = types.LineRefusal;
pub const Result = types.Result;
pub const Spec = types.Spec;
const write_of = @import("domain/importing/confirm/write.zig");
pub const confirm = write_of.confirm;
