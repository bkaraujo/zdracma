//! What a reader takes out of a file of a bank.
//!
//! The interface of `importing/document/`, read as `importing.document`.
pub const batches = @import("domain/importing/document/batches.zig");
const reading_of = @import("domain/importing/document/reading.zig");
pub const clean = reading_of.clean;
const types = @import("domain/importing/document/types.zig");
pub const Document = types.Document;
pub const Issuer = types.Issuer;
pub const Kind = types.Kind;
pub const ParsedLine = types.ParsedLine;
