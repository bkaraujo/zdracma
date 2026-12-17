//! What the domain adds to `commons/money.zig`: the greatest value and the refusals of typed text.
const commons = @import("commons/money.zig");
pub const Money = commons.Money;
const refusal = @import("domain/shared/refusal.zig");

/// The greatest value of a leg or item: 9.999.999.999,99.
pub const max_leg: Money = .of(999_999_999_999);

pub fn parse(source: []const u8, file: []const u8) refusal.Outcome(Money) {
    return .{ .done = Money.parse(source, file) catch |failed| return .{ .refused = switch (failed) {
        error.Invalid => refusal.Refusal.validation("money.invalid").with("text", .{ .text = source }),
        error.TooManyDecimals => refusal.Refusal.validation("money.decimals").with("digits", .{ .plain = 2 }),
    } } };
}
