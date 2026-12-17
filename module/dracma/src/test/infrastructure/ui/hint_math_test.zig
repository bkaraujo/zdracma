const std = @import("std");
const equal = std.testing.expectEqual;

const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");

test "super rounding from its selector: half, double and one period, phase, threshold" {
    try equal(rounding.Super{ .period = 32, .phase = 0, .threshold = 31 }, rounding.Super.of(0x4000, 0x00));
    try equal(rounding.Super{ .period = 128, .phase = 32, .threshold = 64 }, rounding.Super.of(0x4000, 0x98));
    try equal(rounding.Super{ .period = 64, .phase = 16, .threshold = 0 }, rounding.Super.of(0x4000, 0x54));
}

test "each round state keeps the sign; past 0, the smallest of the sign" {
    const none: rounding.Super = .{};
    const cases = [_]struct { mode: rounding.Mode, distance: i32, rounded: i32 }{
        .{ .mode = .off, .distance = -100, .rounded = -100 },
        .{ .mode = .grid, .distance = -100, .rounded = -128 },
        .{ .mode = .half_grid, .distance = 100, .rounded = 96 },
        .{ .mode = .half_grid, .distance = -10, .rounded = -32 },
        .{ .mode = .down, .distance = -100, .rounded = -64 },
        .{ .mode = .up, .distance = 100, .rounded = 128 },
        .{ .mode = .double_grid, .distance = 100, .rounded = 96 },
    };
    for (cases) |case| try equal(case.rounded, rounding.apply(case.mode, none, case.distance));
    try equal(128, rounding.apply(.super, .{ .period = 64, .phase = 0, .threshold = 32 }, 100));
    try equal(90, rounding.apply(.super_45, .{ .period = 45, .phase = 0, .threshold = 22 }, 100));
    // A phase above the threshold: a small distance goes to the phase, with its sign.
    const late: rounding.Super = .{ .period = 64, .phase = 48, .threshold = 0 };
    try equal(48, rounding.apply(.super, late, 10));
    try equal(-48, rounding.apply(.super, late, -10));
    try equal(-176, rounding.apply(.super, late, -200));
}

test "fixed point: a 0 divisor gives the largest value; unit vectors of any size and sign" {
    const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
    try equal(0x7FFFFFFF, fixed.mulDiv(1, 1, 0));
    try equal(0x7FFFFFFF, fixed.mulDivNoRound(1, 1, 0));
    try equal(0x7FFFFFFF, fixed.divFix(1, 0));
    try equal(-3, fixed.mulDiv(6, -1, 2));
    try equal(null, fixed.normalize(0, 0));
    const small = fixed.unit(3, -4);
    try std.testing.expect(@abs(small[0] - 9830) <= 1 and @abs(small[1] + 13107) <= 1);
    const large = fixed.unit(0x40000000, -0x40000000);
    try std.testing.expect(@abs(large[0] - 11585) <= 1 and @abs(large[1] + 11585) <= 1);
    try equal([2]i32{ 0, -0x4000 }, fixed.unit(0, -9));
    try equal([2]i32{ 0x4000, 0 }, fixed.unit(9, 0));
}
