//! What the review of a document adds up to.
//!
//! The interface of `importing/review/totals/`, read as `importing.review.totals`.
const sum_of = @import("domain/importing/review/totals/sum.zig");
pub const of = sum_of.of;
const types = @import("domain/importing/review/totals/types.zig");
pub const Totals = types.Totals;
