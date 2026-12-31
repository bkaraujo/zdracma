//! The types of `importing/review/totals`.
const Money = @import("domain/shared.zig").money.Money;

/// How many lines go and their total, and how many are in the book already.
pub const Totals = struct { count: usize = 0, sum: Money = .zero, seen: usize = 0 };
