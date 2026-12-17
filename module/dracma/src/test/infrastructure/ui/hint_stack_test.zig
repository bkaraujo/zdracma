const std = @import("std");
const equal = std.testing.expectEqualSlices;

const support = @import("support/hint.zig");

fn stackOf(code: []const u8) ![]const i32 {
    const m = struct {
        var value: support.Machine = .{};
    };
    m.value = .{};
    m.value.init(&support.square);
    try m.value.run(code);
    return m.value.stack();
}

fn fails(code: []const u8) !void {
    var m: support.Machine = .{};
    m.init(&support.square);
    try std.testing.expectError(error.Hint, m.run(code));
}

test "pushing bytes and words" {
    try equal(i32, &.{ 1, 255 }, try stackOf(&.{ 0x40, 2, 1, 255 }));
    try equal(i32, &.{ -2, 300 }, try stackOf(&.{ 0x41, 2, 0xFF, 0xFE, 1, 44 }));
    try equal(i32, &.{ 7, 8, 9 }, try stackOf(&.{ 0xB2, 7, 8, 9 }));
    try equal(i32, &.{ -1, 2 }, try stackOf(&.{ 0xB9, 0xFF, 0xFF, 0, 2 }));
    // More values than the stack holds; data past the code.
    var many: [66]u8 = @splat(0);
    many[0] = 0x40;
    many[1] = 64;
    const zeros: [64]i32 = @splat(0);
    try equal(i32, &zeros, try stackOf(many[0..66]));
    var over: [68]u8 = @splat(0);
    over[0] = 0x40;
    over[1] = 64;
    over[66] = 0xB0;
    try fails(&over);
    var full: [68]u8 = @splat(0);
    @memcpy(full[0..4], &[_]u8{ 0xB0, 1, 0x40, 64 });
    try fails(&full);
    try fails(&.{ 0x40, 3, 1 });
    try fails(&.{0x40});
    try fails(&.{ 0xB8, 1 });
}

test "moving values" {
    try equal(i32, &.{ 5, 5 }, try stackOf(&.{ 0xB0, 5, 0x20 }));
    try equal(i32, &.{1}, try stackOf(&.{ 0xB1, 1, 2, 0x21 }));
    try equal(i32, &.{}, try stackOf(&.{ 0xB1, 1, 2, 0x22 }));
    try equal(i32, &.{ 2, 1 }, try stackOf(&.{ 0xB1, 1, 2, 0x23 }));
    try equal(i32, &.{ 1, 2, 2 }, try stackOf(&.{ 0xB1, 1, 2, 0x24 }));
    // CINDEX and MINDEX, 2 down; then out of the stack.
    try equal(i32, &.{ 1, 2, 3, 2 }, try stackOf(&.{ 0xB3, 1, 2, 3, 2, 0x25 }));
    try equal(i32, &.{ 1, 3, 2 }, try stackOf(&.{ 0xB3, 1, 2, 3, 2, 0x26 }));
    try fails(&.{ 0xB1, 1, 2, 0x25 });
    try fails(&.{ 0xB1, 1, 0, 0x26 });
    // ROLL: the third to the top.
    try equal(i32, &.{ 2, 3, 1 }, try stackOf(&.{ 0xB2, 1, 2, 3, 0x8A }));
}

test "too few values are zeros, as in FreeType" {
    try equal(i32, &.{0}, try stackOf(&.{0x60}));
    try equal(i32, &.{0}, try stackOf(&.{ 0xB0, 4, 0x61, 0x63 }));
}

test "comparisons and logic" {
    const cases = [_]struct { op: u8, a: u8, b: u8, want: i32 }{
        .{ .op = 0x50, .a = 1, .b = 2, .want = 1 }, .{ .op = 0x51, .a = 2, .b = 2, .want = 1 },
        .{ .op = 0x52, .a = 1, .b = 2, .want = 0 }, .{ .op = 0x53, .a = 2, .b = 2, .want = 1 },
        .{ .op = 0x54, .a = 1, .b = 2, .want = 0 }, .{ .op = 0x55, .a = 1, .b = 2, .want = 1 },
        .{ .op = 0x5A, .a = 1, .b = 2, .want = 1 }, .{ .op = 0x5A, .a = 0, .b = 2, .want = 0 },
        .{ .op = 0x5B, .a = 0, .b = 2, .want = 1 }, .{ .op = 0x5B, .a = 0, .b = 0, .want = 0 },
        .{ .op = 0x8B, .a = 1, .b = 2, .want = 2 }, .{ .op = 0x8C, .a = 1, .b = 2, .want = 1 },
    };
    for (cases) |case| try equal(i32, &.{case.want}, try stackOf(&.{ 0xB1, case.a, case.b, case.op }));
    try equal(i32, &.{ 1, 0 }, try stackOf(&.{ 0xB1, 3, 0, 0x5C, 0x23, 0x5C }));
    // ODD and EVEN of the value rounded to the grid: 96 rounds to 128, 95 to 64.
    try equal(i32, &.{ 0, 1 }, try stackOf(&.{ 0xB0, 96, 0x56, 0xB0, 96, 0x57 }));
    try equal(i32, &.{1}, try stackOf(&.{ 0xB0, 95, 0x56 }));
}

test "arithmetic in 26.6" {
    try equal(i32, &.{100}, try stackOf(&.{ 0xB1, 60, 40, 0x60 }));
    try equal(i32, &.{20}, try stackOf(&.{ 0xB1, 60, 40, 0x61 }));
    // 1.5 / 0.5 = 3; 1.5 × 0.5 = 0.75; division truncates, multiplication rounds.
    try equal(i32, &.{192}, try stackOf(&.{ 0xB1, 96, 32, 0x62 }));
    try equal(i32, &.{48}, try stackOf(&.{ 0xB1, 96, 32, 0x63 }));
    try equal(i32, &.{21}, try stackOf(&.{ 0xB1, 1, 3, 0x62 }));
    try equal(i32, &.{1}, try stackOf(&.{ 0xB1, 1, 33, 0x63 }));
    try fails(&.{ 0xB1, 1, 0, 0x62 });
    try equal(i32, &.{ 5, 5 }, try stackOf(&.{ 0xB9, 0xFF, 0xFB, 0, 5, 0x64, 0x23, 0x64 }));
    try equal(i32, &.{-5}, try stackOf(&.{ 0xB0, 5, 0x65 }));
    try equal(i32, &.{ 64, 128 }, try stackOf(&.{ 0xB0, 100, 0x66, 0xB0, 100, 0x67 }));
}

test "ROUND in the round state, NROUND as it is" {
    try equal(i32, &.{ 128, 100 }, try stackOf(&.{ 0xB0, 100, 0x68, 0xB0, 100, 0x6C }));
    try equal(i32, &.{-128}, try stackOf(&.{ 0xB8, 0xFF, 0xA0, 0x6B }));
}

test "instructions the interpreter does not know, and the end of a function outside one" {
    try fails(&.{0x28});
    try fails(&.{0x2D});
    try fails(&.{0x89});
}

test "a run stops after a million instructions" {
    const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
    const code = try std.testing.allocator.alloc(u8, machine.max_instructions + 1);
    defer std.testing.allocator.free(code);
    @memset(code, 0x00);
    try fails(code);
    try equal(i32, &.{}, try stackOf(code[0..machine.max_instructions]));
}
