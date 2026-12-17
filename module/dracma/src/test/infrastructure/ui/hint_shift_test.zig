const std = @import("std");
const equal = std.testing.expectEqual;
const slices = std.testing.expectEqualSlices;
const fails = std.testing.expectError;

const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const support = @import("support/hint.zig");

/// The glyph's square, with point 4 moved 64 up and 64 right since its original place.
fn machine(m: *support.Machine) void {
    m.* = .{};
    m.init(&support.square);
    m.points[1].cur[4] = .{ 192, 192 };
}

fn y(m: *const support.Machine, point: usize) i32 {
    return m.cur(1, point)[1];
}

test "SHP moves points by how far the reference moved; in x only in native mode, in y not after both IUP" {
    var m: support.Machine = undefined;
    machine(&m);
    // SRP2 4, SLOOP 2, SHP[rp2] 6 and 5.
    try m.run(&.{ 0x00, 0xB3, 5, 6, 2, 4, 0x12, 0x17, 0x32 });
    try equal(192, y(&m, 5));
    try equal(576, y(&m, 6));
    try equal(state.touched_y, m.points[1].flags[5]);
    // SRP1 4, SHP[rp1] 7 in x: marked, not moved; then moved in native mode.
    try m.run(&.{ 0x01, 0xB1, 7, 4, 0x11, 0x33 });
    try equal(128, m.cur(1, 7)[0]);
    try equal(state.touched_x, m.points[1].flags[7]);
    m.ex.mode.backward = false;
    try m.run(&.{ 0x01, 0xB1, 7, 4, 0x11, 0x33 });
    try equal(192, m.cur(1, 7)[0]);
    m.ex.mode.backward = true;
    try m.run(&.{ 0x00, 0x30, 0x31, 0xB1, 0, 4, 0x12, 0x32 });
    try equal(0, y(&m, 0));
    try equal(state.touched_y, m.points[1].flags[0]);
    try fails(error.Hint, m.run(&.{ 0xB1, 0, 9, 0x12, 0x32 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 4, 0x12, 0x32 }));
}

test "SHC moves a contour but the reference; in the twilight zone, all its points as contour 0" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0x00, 0xB1, 1, 4, 0x12, 0x34 });
    try equal(192, y(&m, 4));
    try equal(192, y(&m, 5));
    try equal(576, y(&m, 7));
    try equal(0, y(&m, 3) - 640);
    try m.run(&.{ 0x00, 0xB1, 0, 4, 0x12, 0x34 });
    try equal(64, y(&m, 0));
    try equal(704, y(&m, 3));
    try fails(error.Hint, m.run(&.{ 0xB1, 4, 2, 0x34 }));
    // SZP2 twilight: its four points, the reference in the glyph.
    try m.run(&.{ 0x00, 0xB2, 0, 4, 0, 0x15, 0x12, 0x34 });
    for (0..4) |point| try equal(64, m.cur(0, point)[1]);
    try equal(state.touched_y, m.points[0].flags[3]);
    try fails(error.Hint, m.run(&.{ 0xB2, 1, 4, 0, 0x15, 0x12, 0x34 }));
}

test "SHZ moves a zone, untouched, but the reference: the glyph to its last contour, the twilight zone whole" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0x01, 0xB1, 1, 4, 0x12, 0x36 });
    try equal(512, m.cur(1, 5)[0]);
    try m.run(&.{ 0x00, 0xB1, 1, 4, 0x12, 0x36 });
    try equal(64, y(&m, 0));
    try equal(192, y(&m, 4));
    try equal(576, y(&m, 7));
    try equal(0, m.points[1].flags[0]);
    // The twilight zone: by rp1 (point 0, now 64 up), then by rp2.
    try m.run(&.{ 0x00, 0xB2, 0, 4, 0, 0x15, 0x12, 0x37 });
    try equal(64, m.cur(0, 0)[1]);
    try m.run(&.{ 0x00, 0xB2, 0, 4, 0, 0x15, 0x12, 0x36 });
    try equal(128, m.cur(0, 3)[1]);
    try fails(error.Hint, m.run(&.{ 0xB0, 2, 0x36 }));
    // A glyph of no contour has no point to shift.
    m = .{};
    m.init(&.{ .{ 0, 0 }, .{ 0, 64 } });
    m.points[1].cur[1] = .{ 0, 128 };
    try m.run(&.{ 0x00, 0xB1, 0, 1, 0x12, 0x36 });
    try equal(0, y(&m, 0));
}

test "SHPIX in backward compatibility: y only, touched points, composites and the twilight zone, until both IUP" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0x00, 0xB1, 5, 64, 0x38 });
    try equal(128, y(&m, 5));
    m.points[1].flags[5] = state.touched_y;
    try m.run(&.{ 0x00, 0xB1, 5, 64, 0x38 });
    try equal(192, y(&m, 5));
    m.ex.mode.composite = true;
    try m.run(&.{ 0x00, 0xB1, 6, 64, 0x38 });
    try equal(576, y(&m, 6));
    m.ex.mode.composite = false;
    try m.run(&.{ 0x00, 0x30, 0x31, 0xB1, 5, 64, 0x38 });
    try equal(192, y(&m, 5));
    try m.run(&.{ 0x00, 0xB2, 2, 64, 0, 0x15, 0x38 });
    try equal(64, m.cur(0, 2)[1]);
    try m.run(&.{ 0x01, 0xB2, 5, 64, 1, 0x15, 0x38 });
    try equal(512, m.cur(1, 5)[0]);
    m.ex.mode.backward = false;
    try m.run(&.{ 0x01, 0xB1, 7, 64, 0x38 });
    try equal(192, m.cur(1, 7)[0]);
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 64, 0x38 }));
}

test "IP keeps points where they were between the references; equal references keep the distance" {
    var m: support.Machine = undefined;
    machine(&m);
    // rp1 4 and rp2 5 at the same height in font units: 6 keeps 384 above 4 (now 192), 5 its 0 from it.
    try m.run(&.{ 0x00, 0xB4, 6, 5, 2, 5, 4, 0x11, 0x12, 0x17, 0x39 });
    try equal(576, y(&m, 6));
    try equal(192, y(&m, 5));
    // In the twilight zone from the original points: 50 of 100 becomes 100 of 200.
    m.points[0].org[1] = .{ 0, 100 };
    m.points[0].cur[1] = .{ 0, 200 };
    m.points[0].org[2] = .{ 0, 50 };
    m.points[0].cur[2] = .{ 0, 50 };
    try m.run(&.{ 0x00, 0xB3, 2, 1, 0, 0, 0x16, 0x11, 0x12, 0x39 });
    try equal(100, m.cur(0, 2)[1]);
    try fails(error.Hint, m.run(&.{ 0xB1, 4, 9, 0x11, 0x39 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 4, 9, 0x12, 0x39 }));
    try fails(error.Hint, m.run(&.{ 0xB0, 9, 0x39 }));
}

test "UTP unmarks the axes of the freedom vector" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].flags[4] = state.touched_x | state.touched_y | state.on_curve;
    try m.run(&.{ 0x01, 0xB0, 4, 0x29 });
    try equal(state.touched_y | state.on_curve, m.points[1].flags[4]);
    try m.run(&.{ 0x00, 0xB0, 4, 0x29 });
    try equal(state.on_curve, m.points[1].flags[4]);
    try fails(error.Hint, m.run(&.{ 0xB0, 9, 0x29 }));
}

test "FLIPPT, FLIPRGON and FLIPRGOFF change points on and off the curve, not after both IUP" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0xB0, 4, 0x80 });
    try equal(state.on_curve, m.points[1].flags[4]);
    try m.run(&.{ 0xB1, 4, 6, 0x82 });
    try slices(u8, &.{ 0, 0, 0 }, m.points[1].flags[4..7]);
    try m.run(&.{ 0xB1, 5, 6, 0x81 });
    try slices(u8, &.{ 0, state.on_curve, state.on_curve }, m.points[1].flags[4..7]);
    try m.run(&.{ 0x30, 0x31, 0xB1, 4, 4, 0x81, 0xB0, 5, 0x80 });
    try equal(0, m.points[1].flags[4]);
    try equal(state.on_curve, m.points[1].flags[5]);
    try slices(i32, &.{5}, m.stack());
    try fails(error.Hint, m.run(&.{ 0xB0, 9, 0x80 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 4, 9, 0x81 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 4, 0x81 }));
}
