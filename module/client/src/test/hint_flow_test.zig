const std = @import("std");
const support = @import("support/hint.zig");

const slices = std.testing.expectEqualSlices;

fn machine() support.Machine {
    return .{};
}

test "IF, ELSE and EIF, nested" {
    var m = machine();
    m.init(&support.square);
    try m.run(&.{ 0xB0, 1, 0x58, 0xB0, 5, 0x1B, 0xB0, 6, 0x59 });
    try slices(i32, &.{5}, m.stack());
    try m.run(&.{ 0xB0, 0, 0x58, 0xB0, 5, 0x1B, 0xB0, 6, 0x59 });
    try slices(i32, &.{6}, m.stack());
    try m.run(&.{ 0xB0, 0, 0x58, 0xB0, 1, 0x58, 0x1B, 0x59, 0xB0, 5, 0x59, 0xB0, 7 });
    try slices(i32, &.{7}, m.stack());
    try m.run(&.{ 0xB0, 1, 0x58, 0xB0, 5, 0x1B, 0xB0, 0, 0x58, 0x59, 0x59, 0xB0, 8 });
    try slices(i32, &.{ 5, 8 }, m.stack());
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 0, 0x58, 0xB0, 1 }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 0, 0x58, 0xB1, 1 }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 1, 0x58, 0x1B, 0xB0, 1 }));
}

test "jumps, forward and backward, and their bounds" {
    var m = machine();
    m.init(&support.square);
    try m.run(&.{ 0xB0, 3, 0x1C, 0xB0, 1, 0xB0, 2 });
    try slices(i32, &.{2}, m.stack());
    try m.run(&.{ 0xB1, 3, 1, 0x78, 0xB0, 1, 0xB1, 3, 1, 0x79, 0xB0, 3 });
    try slices(i32, &.{3}, m.stack());
    try m.run(&.{ 0xB1, 3, 0, 0x79, 0xB0, 1, 0xB1, 3, 0, 0x78, 0xB0, 3 });
    try slices(i32, &.{3}, m.stack());
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 0, 0x1C }));
    // A jump of 0 runs itself again, here with the next value.
    try m.run(&.{ 0xB1, 9, 0, 0x1C });
    try slices(i32, &.{}, m.stack());
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB8, 0xFF, 0x00, 0x1C }));
    // Back to the start for ever: stopped by the budget of backward jumps.
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB8, 0xFF, 0xFD, 0x1C }));
}

test "functions: definitions, calls, loops" {
    var m = machine();
    m.init(&support.square);
    // Function 1 pushes 7; function 0 jumps over a push within itself.
    try m.runIn(.font, &.{ 0xB0, 1, 0x2C, 0xB0, 7, 0x2D, 0xB0, 0, 0x2C, 0xB0, 3, 0x1C, 0xB0, 9, 0x2D });
    try m.run(&.{ 0xB1, 1, 0, 0x2B, 0x2B, 0xB1, 2, 1, 0x2A, 0xB1, 0, 1, 0x2A, 0xB1, 9, 9 });
    try slices(i32, &.{ 7, 7, 7, 9, 9 }, m.stack());
    // Defined again, the same function changes.
    try m.runIn(.font, &.{ 0xB0, 1, 0x2C, 0xB0, 8, 0x2D, 0xB0, 1, 0x2B });
    try slices(i32, &.{8}, m.stack());
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 5, 0x2B }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB8, 0xFF, 0xFF, 0x2B }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 1, 5, 0x2A }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB9, 0x7F, 0xFF, 0, 1, 0x2A }));
}

test "definitions only in the font and control value programs, well formed" {
    var m = machine();
    m.init(&support.square);
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 0, 0x2C, 0x2D }));
    try std.testing.expectError(error.Hint, m.runIn(.font, &.{ 0xB8, 0xFF, 0xFF, 0x2C, 0x2D }));
    try std.testing.expectError(error.Hint, m.runIn(.font, &.{ 0xB0, 0, 0x2C, 0x2C, 0x2D }));
    try std.testing.expectError(error.Hint, m.runIn(.font, &.{ 0xB0, 0, 0x2C, 0x89, 0x2D }));
    try std.testing.expectError(error.Hint, m.runIn(.font, &.{ 0xB0, 0, 0x2C, 0xB0 }));
    // Five functions where four fit.
    try std.testing.expectError(error.Hint, m.runIn(.cvt, &.{
        0xB4, 4, 3, 2, 1, 0, 0x2C, 0x2D, 0x2C, 0x2D, 0x2C, 0x2D, 0x2C, 0x2D, 0x2C, 0x2D,
    }));
    try m.run(&.{ 0xB1, 3, 0, 0x2B, 0x2B });
}

test "jumps out of a function, calls too deep, a function cut short" {
    var m = machine();
    m.init(&support.square);
    try m.runIn(.font, &.{ 0xB0, 0, 0x2C, 0xB0, 9, 0x1C, 0x2D, 0xB0, 1, 0x2C, 0xB0, 1, 0x2B, 0x2D });
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 0, 0x2B }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 1, 0x2B }));
    // Function 1 runs past the end of the font program once it is shorter.
    m.ex.program.codes[0] = m.ex.program.codes[0][0..12];
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 1, 0x2B }));
}
