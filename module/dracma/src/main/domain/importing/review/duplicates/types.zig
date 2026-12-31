//! The types of `importing/review/duplicates`.
const std = @import("std");

const date = @import("commons/time.zig").date;
const matching_of = @import("domain/importing/review/duplicates/matching.zig");
const money = @import("domain/shared.zig").money;
const Money = money.Money;

/// A transaction in the account, with what its purchase legs did to the balance; one without a name has an empty one.
pub const Written = struct { day: date.Date, value: Money, name: []const u8 };

/// A reversal or refund in the account: a line is matched with it by day and value only.
pub const Credit = struct { day: date.Date, value: Money };

/// What the account has that no line of the document took yet.
pub const Seen = struct {
    written: std.ArrayList(Written) = .empty,
    credits: std.ArrayList(Credit) = .empty,

    pub const take = matching_of.take;
};
