const std = @import("std");
const equal = std.testing.expectEqual;
const fails = std.testing.expectError;

const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const support = @import("support/hint.zig");

fn machine(m: *support.Machine) void {
    m.* = .{};
    m.init(&support.square);
}

fn y(m: *const support.Machine, point: usize) i32 {
    return m.cur(1, point)[1];
}

test "IUP runs once per axis in backward compatibility, each time in native mode" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].flags[4] = state.touched_y;
    m.points[1].cur[4] = .{ 128, 192 };
    // y, x, then y again: the third does nothing, nor does a move after.
    m.points[1].flags[5] = 0;
    try m.run(&.{ 0x30, 0x31, 0xB0, 4, 0x12, 0xB0, 6, 0x32, 0x30 });
    try equal(576, y(&m, 6));
    m.points[1].cur[6] = .{ 512, 512 };
    m.ex.mode.backward = false;
    // Each shifts by how far the touched point moved, as FreeType: twice.
    try m.run(&.{ 0x30, 0x30 });
    try equal(640, y(&m, 6));
}

test "IUP places points between two touched ones at one place where they are" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].org[5] = .{ 512, 300 };
    m.points[1].orus[5] = .{ 512, 300 };
    m.points[1].cur[5] = .{ 512, 300 };
    m.points[1].flags[4] = state.touched_y;
    m.points[1].flags[6] = state.touched_y;
    m.points[1].cur[4] = .{ 128, 200 };
    m.points[1].cur[6] = .{ 512, 200 };
    try m.run(&.{0x30});
    try equal(200, y(&m, 5));
}

test "a delta instruction needs its pairs on the stack, DELTAC a control value" {
    var m: support.Machine = undefined;
    machine(&m);
    try fails(error.Hint, m.run(&.{ 0xB0, 5, 0x5D }));
    try fails(error.Hint, m.run(&.{ 0xB8, 0xFF, 0xFF, 0x5D }));
    try fails(error.Hint, m.run(&.{ 0xB2, 0x08, 9, 1, 0x73 }));
    try fails(error.Hint, m.run(&.{ 0xB9, 0, 0x08, 0xFF, 0xFF, 0xB0, 1, 0x74 }));
}

test "after both IUP a move in y only marks the point" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].cur[4] = .{ 150, 150 };
    try m.run(&.{ 0x00, 0x30, 0x31, 0xB0, 4, 0x2F });
    try equal(150, y(&m, 4));
    try equal(state.touched_y, m.points[1].flags[4]);
}
