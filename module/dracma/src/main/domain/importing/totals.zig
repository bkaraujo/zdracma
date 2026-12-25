//! What the review of a document adds up to.
const reviews = @import("domain/importing/review.zig");
const Money = @import("domain/shared/money.zig").Money;

/// How many lines go and their total, and how many are in the book already.
pub const Totals = struct { count: usize = 0, sum: Money = .zero, seen: usize = 0 };

/// `choices` has, for each line, whether to `include` it: only a new one goes.
pub fn of(lines: []const reviews.Line, choices: anytype) Totals {
    var result: Totals = .{};
    for (lines, choices) |line, choice| {
        result.seen += @intFromBool(line.status == .duplicate);
        if (line.status != .new or !choice.include) continue;
        result.count += 1;
        result.sum = result.sum.plus(line.parsed.amount);
    }
    return result;
}
