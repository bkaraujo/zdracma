//! The days of closing and of payment an invoice shows, against those of the account of the card: it fills those the
//! account lacks, and tells when they are not the ones it has.
//!
//! The interface of `importing/review/cycle/`, read as `importing.review.cycle`.
const days_of = @import("domain/importing/review/cycle/days.zig");
pub const filled = days_of.filled;
pub const fits = days_of.fits;
pub const of = days_of.of;
const types = @import("domain/importing/review/cycle/types.zig");
pub const Cycle = types.Cycle;
pub const State = types.State;
