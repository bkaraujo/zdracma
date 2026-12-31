//! A credit written as the reversal or refund of a purchase, over what the purchase already has.
//!
//! The interface of `importing/confirm/given_back/`, read as `importing.confirm.given_back`.
const reversing_of = @import("domain/importing/confirm/given_back/reversing.zig");
pub const givenBack = reversing_of.givenBack;
const types = @import("domain/importing/confirm/given_back/types.zig");
pub const Credit = types.Credit;
