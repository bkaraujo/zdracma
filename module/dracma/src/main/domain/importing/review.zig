//! A document seen against the account it goes into: what is new, and where each line would go.
//!
//! The interface of `importing/review/`, read as `importing.review`.
pub const cycle = @import("domain/importing/review/cycle.zig");
pub const duplicates = @import("domain/importing/review/duplicates.zig");
pub const targets = @import("domain/importing/review/targets.zig");
pub const totals = @import("domain/importing/review/totals.zig");
const types = @import("domain/importing/review/types.zig");
pub const Line = types.Line;
pub const Review = types.Review;
pub const Source = types.Source;
pub const Status = types.Status;
const view_of = @import("domain/importing/review/view.zig");
pub const accounts = view_of.accounts;
pub const likely = view_of.likely;
pub const review = view_of.review;
