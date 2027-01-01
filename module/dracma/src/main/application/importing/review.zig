//! Importação as the server computes it, so that a client only draws it: a document read from a file of a bank, seen
//! against the account it goes into (the one asked, or the most likely), each line with whether it is new, where it
//! goes and why, and what the client chose for it (imported or not, into which category); and what the choices come to
//! (how many lines go, their total, the warning that stops Importar). Writing them is `confirmed`: the lines chosen,
//! all or none, through the use case of changes. The results live in `scratch` and borrow from the ledger and the
//! document: valid until either changes.
//!
//! The interface of `importing/review/`, read as `importing.review`.
const review_use_case = @import("application/importing/review/review_use_case.zig");
pub const specOf = review_use_case.specOf;
pub const warningOf = review_use_case.warningOf;
const types = @import("application/importing/review/types.zig");
pub const Account = types.Account;
pub const Choice = types.Choice;
pub const Held = types.Held;
pub const Line = types.Line;
pub const Review = types.Review;
pub const ReviewUseCase = types.ReviewUseCase;
pub const Source = types.Source;
