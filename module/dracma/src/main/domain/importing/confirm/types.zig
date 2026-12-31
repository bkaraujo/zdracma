//! The types of `importing/confirm`.
const written = @import("domain/importing/confirm/changes.zig");
const pending = @import("domain/importing/confirm/pending.zig");
const Entry = pending.Entry;
const documents = @import("domain/importing/document.zig");
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// The document, the account it goes into and the lines chosen to be written.
pub const Spec = struct {
    document: documents.Document,
    account: Id,
    entries: []const Entry,
    /// Writes even when the lines don't add up to the total declared.
    accept_difference: bool = false,
    source: ids.Source,
};

/// The line refused; null is the whole.
pub const LineRefusal = struct { index: ?i64 = null, refusal: Refusal };

/// All that is to be written, or the first refusal found, which leaves the ledger as it is.
pub const Result = union(enum) { done: written.Changes, refused: LineRefusal };
