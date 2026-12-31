//! The lines already in the account. Each transaction or credit given back stands for one line.
//!
//! The interface of `importing/review/duplicates/`, read as `importing.review.duplicates`.
const matching_of = @import("domain/importing/review/duplicates/matching.zig");
pub const seen = matching_of.seen;
const types = @import("domain/importing/review/duplicates/types.zig");
pub const Seen = types.Seen;
