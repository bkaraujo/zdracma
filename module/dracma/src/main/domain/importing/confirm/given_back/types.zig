//! The types of `importing/confirm/given_back`.
const documents = @import("domain/importing/document.zig");
const targets = @import("domain/importing/review/targets.zig");
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const refusals = @import("domain/shared.zig").refusal;

pub const Outcome = refusals.Outcome(Transaction);

/// A line of the document and what it gives back.
pub const Credit = struct { target: targets.Target, line: documents.ParsedLine };
