//! The types of `importing/review/cycle`.

/// `fill`: the account lacks a day, or both, and has no other; `same`: it has these; `differs`: it has others.
pub const State = enum { fill, same, differs };

/// The days of the month the invoice shows, and how they stand against those of the account.
pub const Cycle = struct { closing_day: u8, due_day: u8, state: State };
