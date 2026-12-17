const std = @import("std");
const equal = std.testing.expectEqual;
const slices = std.testing.expectEqualSlices;

const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const support = @import("support/hint.zig");

test "vectors on the axes, read back" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.run(&.{ 0x00, 0x0C, 0x0D });
    try slices(i32, &.{ 0, 0x4000, 0, 0x4000 }, m.stack());
    try m.run(&.{ 0x01, 0x02, 0x05, 0x0C, 0x0D });
    try slices(i32, &.{ 0, 0x4000, 0x4000, 0 }, m.stack());
    try m.run(&.{ 0x03, 0x04, 0x0C, 0x0D });
    try slices(i32, &.{ 0x4000, 0, 0, 0x4000 }, m.stack());
    try m.run(&.{ 0x0E, 0x0D });
    try slices(i32, &.{ 0x4000, 0 }, m.stack());
}

test "vectors along a line, across it, and from the stack" {
    var m: support.Machine = .{};
    m.init(&support.square);
    // From point 0 (on top) to point 1: the x axis; turned left, the y axis.
    try m.run(&.{ 0xB1, 1, 0, 0x06, 0x0C });
    try slices(i32, &.{ 0x4000, 0 }, m.stack());
    try m.run(&.{ 0xB1, 1, 0, 0x07, 0x0C, 0xB1, 1, 0, 0x09, 0x0D });
    try slices(i32, &.{ 0, 0x4000, 0, 0x4000 }, m.stack());
    try m.run(&.{ 0xB1, 0, 1, 0x08, 0x0D });
    try slices(i32, &.{ -0x4000, 0 }, m.stack());
    // Two points at one place: the x axis, even across.
    try m.run(&.{ 0xB1, 2, 2, 0x07, 0x0C });
    try slices(i32, &.{ 0x4000, 0 }, m.stack());
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x06 }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 0, 9, 0x06 }));
    // SPVFS and SFVFS; both 0 keep the vector.
    try m.run(&.{ 0xB0, 0, 0xB8, 0x40, 0, 0x0B, 0x0D, 0xB1, 0, 0, 0x0A, 0x0C });
    try slices(i32, &.{ 0, 0x4000, 0x4000, 0 }, m.stack());
    try m.run(&.{ 0xB9, 0x2D, 0x41, 0x2D, 0x41, 0x0A, 0x0C });
    try slices(i32, &fixed.unit(0x2D41, 0x2D41), m.stack());
}

test "the dual vector from the original points" {
    var m: support.Machine = .{};
    m.init(&support.square);
    m.points[1].cur[1] = .{ 640, 64 };
    try m.run(&.{ 0xB1, 1, 0, 0x86, 0x0C });
    try slices(i32, &fixed.unit(640, 64), m.stack());
    try slices(i32, &.{ 0x4000, 0 }, &m.ex.gs.dual);
    // Original points at one place: the dual vector is the x axis and the projection vector does not turn.
    m.points[1].org[5] = .{ 128, 128 };
    try m.run(&.{ 0xB1, 5, 4, 0x87, 0x0C });
    try slices(i32, &.{ 0x4000, 0 }, m.stack());
    try slices(i32, &.{ 0x4000, 0 }, &m.ex.gs.dual);
    try m.run(&.{ 0xB1, 1, 0, 0x87 });
    try slices(i32, &.{ 0, 0x4000 }, &m.ex.gs.dual);
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x86 }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 0, 9, 0x86 }));
}

test "reference points, zones and the loop" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.run(&.{ 0xB2, 5, 6, 7, 0x10, 0x11, 0x12 });
    try slices(u16, &.{ 7, 6, 5 }, &m.ex.gs.rp);
    try m.run(&.{ 0xB2, 0, 1, 0, 0x13, 0x14, 0x15 });
    try slices(u1, &.{ 0, 1, 0 }, &m.ex.gs.gep);
    try m.run(&.{ 0xB0, 1, 0x16 });
    try slices(u1, &.{ 1, 1, 1 }, &m.ex.gs.gep);
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 2, 0x13 }));
    try m.run(&.{ 0xB0, 5, 0x17 });
    try equal(5, m.ex.gs.loop);
    try m.run(&.{ 0xB9, 0x40, 0, 0x40, 0, 0x63, 0x17 });
    try equal(0xFFFF, m.ex.gs.loop);
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB8, 0xFF, 0xFF, 0x17 }));
}

test "round states" {
    var m: support.Machine = .{};
    m.init(&support.square);

    const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");
    const cases = [_]struct { op: u8, mode: rounding.Mode }{
        .{ .op = 0x19, .mode = .half_grid }, .{ .op = 0x18, .mode = .grid }, .{ .op = 0x3D, .mode = .double_grid },
        .{ .op = 0x7A, .mode = .off },       .{ .op = 0x7C, .mode = .up },   .{ .op = 0x7D, .mode = .down },
    };
    for (cases) |case| {
        try m.run(&.{case.op});
        try equal(case.mode, m.ex.gs.round);
    }
    // Period 1, phase 1/4, threshold 1/2 - 1/2 = 0.
    try m.run(&.{ 0xB0, 0x54, 0x76 });
    try equal(rounding.Mode.super, m.ex.gs.round);
    try equal(rounding.Super{ .period = 64, .phase = 16, .threshold = 0 }, m.ex.gs.super);
    try m.run(&.{ 0xB0, 0x48, 0x77 });
    try equal(rounding.Mode.super_45, m.ex.gs.round);
    try equal(rounding.Super{ .period = 45, .phase = 0, .threshold = 22 }, m.ex.gs.super);
}

test "distances and cut-ins" {
    var m: support.Machine = .{};
    m.init(&support.square);
    m.ex.metrics.scale = 0x20000;
    try m.run(&.{ 0xB4, 32, 10, 20, 30, 40, 0x1A, 0x1D, 0x1E, 0x1F, 0x4E });
    try equal(40, m.ex.gs.minimum_distance);
    try equal(30, m.ex.gs.control_value_cutin);
    try equal(20, m.ex.gs.single_width_cutin);
    try equal(20, m.ex.gs.single_width);
    try equal(false, m.ex.gs.auto_flip);
    try slices(i32, &.{32}, m.stack());
    try m.run(&.{ 0x4D, 0xB1, 1, 2, 0x7E, 0x7F });
    try equal(true, m.ex.gs.auto_flip);
    try slices(i32, &.{}, m.stack());
}

test "delta base and shift" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.run(&.{ 0xB1, 6, 20, 0x5E, 0x5F });
    try equal(20, m.ex.gs.delta_base);
    try equal(6, m.ex.gs.delta_shift);
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 7, 0x5F }));
    try std.testing.expectError(error.Hint, m.run(&.{ 0xB8, 0xFF, 0xFF, 0x5F }));
}

test "storage and control values" {
    var m: support.Machine = .{};
    m.init(&support.square);
    m.ex.metrics.scale = 0x20000;
    try m.run(&.{ 0xB2, 3, 3, 77, 0x42, 0x43, 0xB2, 1, 1, 90, 0x44, 0x45, 0xB2, 2, 2, 10, 0x70, 0x45 });
    try slices(i32, &.{ 77, 90, 20 }, m.stack());
    try equal(77, m.storage[3]);
    for ([_]u8{ 0x42, 0x44, 0x70 }) |op| {
        try std.testing.expectError(error.Hint, m.run(&.{ 0xB1, 5, 1, op }));
        try std.testing.expectError(error.Hint, m.run(&.{ 0xB9, 0xFF, 0xFF, 0, 1, op }));
    }
    for ([_]u8{ 0x43, 0x45 }) |op| try std.testing.expectError(error.Hint, m.run(&.{ 0xB0, 5, op }));
}

test "the size and what the interpreter says of itself" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.run(&.{ 0x4B, 0x4C, 0xB0, 1, 0x88, 0xB8, 0x1C, 0x40, 0x88, 0xB0, 0x20, 0x88 });
    try slices(i32, &.{ 12, 768, 40, (1 << 13) | (1 << 17) | (1 << 18) | (1 << 19), 0 }, m.stack());
    m.ex.mode.subpixel = false;
    try m.run(&.{ 0xB8, 0x1C, 0x41, 0x88 });
    try slices(i32, &.{40}, m.stack());
}

test "INSTCTRL: flags in prep, backward compatibility in a glyph" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.runIn(.cvt, &.{ 0xB1, 4, 3, 0x8E, 0xB1, 1, 1, 0x8E });
    try equal(5, m.ex.gs.instruct_control);
    try m.runIn(.cvt, &.{ 0xB1, 0, 1, 0x8E });
    try equal(4, m.ex.gs.instruct_control);
    // A selector or a value it does not know does nothing; in a glyph, only selector 3 counts.
    try m.runIn(.cvt, &.{ 0xB1, 0, 4, 0x8E, 0xB1, 0, 0, 0x8E, 0xB1, 1, 3, 0x8E });
    try equal(4, m.ex.gs.instruct_control);
    try m.run(&.{ 0xB1, 4, 3, 0x8E });
    try equal(false, m.ex.mode.backward);
    try m.run(&.{ 0xB1, 1, 1, 0x8E });
    try equal(false, m.ex.mode.backward);
    try m.run(&.{ 0xB1, 0, 3, 0x8E });
    try equal(true, m.ex.mode.backward);
    try m.runIn(.font, &.{ 0xB1, 1, 1, 0x8E });
    try equal(4, m.ex.gs.instruct_control);
}

test "scan control and scan type" {
    var m: support.Machine = .{};
    m.init(&support.square);
    try m.run(&.{ 0xB0, 0xFF, 0x85 });
    try equal(true, m.ex.gs.scan_control);
    try m.run(&.{ 0xB0, 0, 0x85 });
    try equal(false, m.ex.gs.scan_control);
    // At 12 pixels: on below 12, off above 10; neither when the size is not in range.
    try m.run(&.{ 0xB8, 0x01, 12, 0x85 });
    try equal(true, m.ex.gs.scan_control);
    try m.run(&.{ 0xB8, 0x08, 10, 0x85 });
    try equal(false, m.ex.gs.scan_control);
    try m.run(&.{ 0xB8, 0x01, 10, 0x85, 0xB8, 0x08, 12, 0x85 });
    try equal(false, m.ex.gs.scan_control);
    try m.run(&.{ 0xB8, 0x01, 12, 0x85, 0xB8, 0x08, 12, 0x85, 0xB0, 5, 0x85 });
    try equal(true, m.ex.gs.scan_control);
    try m.run(&.{ 0xB0, 4, 0x8D, 0xB8, 0xFF, 0xFF, 0x8D });
    try equal(4, m.ex.gs.scan_type);
}
