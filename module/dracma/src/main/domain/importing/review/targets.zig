//! What a credit may give back: installments of purchases paid by the account, or items of them.
//!
//! The interface of `importing/review/targets/`, read as `importing.review.targets`.
const search_of = @import("domain/importing/review/targets/search.zig");
pub const targetsOf = search_of.targetsOf;
const types = @import("domain/importing/review/targets/types.zig");
pub const Target = types.Target;
