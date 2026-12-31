//! What a review adds up to.
const reviews = @import("domain/importing/review.zig");
const types = @import("domain/importing/review/totals/types.zig");
const Totals = types.Totals;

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
