const std = @import("std");
const equal = std.testing.expectEqual;
const slices = std.testing.expectEqualSlices;
const fails = std.testing.expectError;

const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const support = @import("support/hint.zig");

/// The glyph's square; the code first sets both vectors to y.
fn machine(m: *support.Machine) void {
    m.* = .{};
    m.init(&support.square);
}

fn y(m: *const support.Machine, point: usize) i32 {
    return m.cur(1, point)[1];
}

test "MDAP touches a point, rounded for an odd opcode; in x only in native mode" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].cur[4] = .{ 150, 150 };
    m.points[1].cur[5] = .{ 150, 150 };
    try m.run(&.{ 0x00, 0xB1, 5, 4, 0x2F, 0x2E });
    try equal(128, y(&m, 4));
    try equal(150, y(&m, 5));
    try slices(u16, &.{ 5, 5, 0 }, &m.ex.gs.rp);
    try equal(state.touched_y, m.points[1].flags[4]);
    try m.run(&.{ 0x01, 0xB0, 4, 0x2F });
    try equal(150, m.cur(1, 4)[0]);
    try equal(state.touched_x | state.touched_y, m.points[1].flags[4]);
    m.ex.mode.backward = false;
    try m.run(&.{ 0x01, 0xB0, 4, 0x2F });
    try equal(128, m.cur(1, 4)[0]);
    try fails(error.Hint, m.run(&.{ 0xB0, 9, 0x2E }));
}

test "MIAP to a control value, within the cut-in when rounding, and in the twilight zone" {
    var m: support.Machine = undefined;
    machine(&m);
    // Point 6 at 512 is farther than the cut-in from 640: it stays; point 0 goes to 64, point 1 to 100.
    try m.run(&.{ 0x00, 0xB5, 0, 1, 1, 2, 6, 4, 0x3F, 0x3E, 0x3F });
    try equal(512, y(&m, 6));
    try equal(100, y(&m, 1));
    try equal(64, y(&m, 0));
    try slices(u16, &.{ 0, 0, 0 }, &m.ex.gs.rp);
    try m.run(&.{ 0x00, 0xB2, 1, 4, 0, 0x13, 0x3F });
    try equal([2]i32{ 0, 640 }, m.points[0].org[1]);
    try equal([2]i32{ 0, 640 }, m.cur(0, 1));
    try fails(error.Hint, m.run(&.{ 0xB1, 0, 5, 0x3E }));
    try fails(error.Hint, m.run(&.{ 0xB9, 0, 0, 0xFF, 0xFF, 0x3E }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x3E }));
}

test "MDRP keeps the original distance: rounded, at least the minimum, the single width" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].cur[0] = .{ 0, 10 };
    try m.run(&.{ 0x00, 0xB1, 4, 0, 0x2E, 0xC0, 0xB0, 4, 0xC4 });
    try equal(138, y(&m, 4));
    try slices(u16, &.{ 0, 0, 4 }, &m.ex.gs.rp);
    // From point 4 (rp0 now), point 5 a little below in font units: at least the minimum distance down.
    m.points[1].orus[5] = .{ 512, 100 };
    try m.run(&.{ 0x00, 0xB1, 5, 4, 0x2E, 0xD8 });
    try equal(138 - 64, y(&m, 5));
    try equal(5, m.ex.gs.rp[0]);
    m.points[1].orus[5] = .{ 512, 300 };
    try m.run(&.{ 0x00, 0xB1, 5, 4, 0x2E, 0xC8 });
    try equal(138 + 172, y(&m, 5));
    // A single width of 2 pixels with a cut-in of 0.5: 1.9 pixels up becomes 2; down is not near +2 (as FreeType).
    m.points[1].orus[6] = .{ 0, 128 + 122 };
    m.points[1].orus[7] = .{ 0, 128 - 122 };
    try m.run(&.{ 0x00, 0xB4, 7, 6, 128, 32, 4, 0x2E, 0x1E, 0x1F, 0xC0, 0xC0 });
    try equal(138 + 128, y(&m, 6));
    try equal(138 - 122, y(&m, 7));
    try fails(error.Hint, m.run(&.{ 0xB2, 4, 99, 0x10, 0xC0 }));
    try fails(error.Hint, m.run(&.{ 0xB0, 99, 0xC0 }));
}

test "MDRP from the twilight zone measures the original points" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[0].org[0] = .{ 0, 32 };
    m.points[0].cur[0] = .{ 0, 64 };
    try m.run(&.{ 0x00, 0xB2, 4, 0, 0, 0x13, 0x10, 0xC0 });
    try equal(64 + 96, y(&m, 4));
}

test "MIRP: a control value, flipped to the original's side, cut in, from or into the twilight zone" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0x00, 0xB2, 4, 4, 0, 0x2E, 0xE0 });
    try equal(640, y(&m, 4));
    try slices(u16, &.{ 0, 0, 4 }, &m.ex.gs.rp);
    // Rounded: 640 is far from the original 128, which wins.
    m.points[1].cur[4] = .{ 128, 128 };
    try m.run(&.{ 0x00, 0xB2, 4, 4, 0, 0x2E, 0xF4 });
    try equal(128, y(&m, 4));
    try equal(4, m.ex.gs.rp[0]);
    // From point 4, point 0 lies below: the value flips, unless auto flip is off.
    try m.run(&.{ 0x00, 0xB2, 0, 1, 4, 0x2E, 0xE0 });
    try equal(128 - 64, y(&m, 0));
    try m.run(&.{ 0x00, 0x4E, 0xB2, 0, 1, 4, 0x2E, 0xE0 });
    try equal(128 + 64, y(&m, 0));
    // Control value -1 is 0.
    try m.run(&.{ 0x00, 0xB1, 1, 4, 0x2E, 0xB8, 0xFF, 0xFF, 0xE0 });
    try equal(128, y(&m, 1));
    try fails(error.Hint, m.run(&.{ 0xB1, 1, 5, 0xE0 }));
    try fails(error.Hint, m.run(&.{ 0xB9, 0, 1, 0xFF, 0xFE, 0xE0 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 1, 0xE0 }));
}

test "MIRP: the single width, and points placed in the twilight zone" {
    var m: support.Machine = undefined;
    machine(&m);
    // A single width of -1 pixel, cut-in 0.5: the value 1 is 2 away and stays; -1 becomes 1 (its sign flipped).
    try m.run(&.{ 0x00, 0xB4, 5, 3, 6, 1, 4, 0xB8, 0xFF, 0xC0, 0xB0, 32, 0x1E, 0x1F, 0x2E, 0xE0, 0x4E, 0xE0 });
    try equal(128 + 64, y(&m, 6));
    try equal(128 + 64, y(&m, 5));
    // Point 2 of the twilight zone placed 1 pixel above rp0 in the glyph; the round flag does not cut in across zones.
    try m.run(&.{ 0x00, 0xB3, 2, 1, 4, 0, 0x14, 0x10, 0xE4 });
    try equal([2]i32{ 128, 128 + 64 }, m.points[0].org[2]);
    try equal([2]i32{ 128, 128 + 64 }, m.cur(0, 2));
}

test "MSIRP: a distance from rp0, also in the twilight zone" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0x00, 0xB2, 4, 200, 0, 0x2E, 0x3A });
    try equal(200, y(&m, 4));
    try equal(0, m.ex.gs.rp[0]);
    try m.run(&.{ 0x00, 0xB3, 3, 100, 0, 0, 0x2E, 0x14, 0x3B });
    try equal([2]i32{ 0, 100 }, m.points[0].org[3]);
    try equal(3, m.ex.gs.rp[0]);
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x3A }));
}

test "ALIGNRP and ALIGNPTS" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].cur[0] = .{ 0, 10 };
    try m.run(&.{ 0x00, 0xB3, 4, 5, 2, 0, 0x2E, 0x17, 0x3C });
    try equal(10, y(&m, 4));
    try equal(10, y(&m, 5));
    try fails(error.Hint, m.run(&.{ 0xB2, 4, 5, 3, 0x17, 0x3C }));
    try fails(error.Hint, m.run(&.{ 0xB0, 99, 0x3C }));
    try fails(error.Hint, m.run(&.{ 0xB0, 99, 0x10, 0xB0, 1, 0x3C }));
    machine(&m);
    try m.run(&.{ 0x00, 0xB1, 3, 0, 0x27 });
    try equal(320, y(&m, 0));
    try equal(320, y(&m, 3));
    try fails(error.Hint, m.run(&.{ 0xB1, 3, 9, 0x27 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 3, 0x27 }));
}

test "ISECT: where two lines cross, or the middle of their points when parallel" {
    var m: support.Machine = undefined;
    machine(&m);
    try m.run(&.{ 0xB4, 7, 0, 2, 1, 3, 0x0F });
    try equal([2]i32{ 320, 320 }, m.cur(1, 7));
    try equal(state.touched_x | state.touched_y, m.points[1].flags[7]);
    try m.run(&.{ 0xB4, 7, 0, 1, 4, 5, 0x0F });
    try equal([2]i32{ 320, 64 }, m.cur(1, 7));
    for (0..5) |n| {
        var code = [_]u8{ 0xB4, 7, 0, 1, 4, 5, 0x0F };
        code[1 + n] = 9;
        try fails(error.Hint, m.run(&code));
    }
}

test "GC, SCFS and MD" {
    var m: support.Machine = undefined;
    machine(&m);
    m.points[1].cur[2] = .{ 640, 700 };
    try m.run(&.{ 0x00, 0xB1, 2, 2, 0x46, 0x23, 0x47 });
    try slices(i32, &.{ 700, 640 }, m.stack());
    try m.run(&.{ 0x00, 0xB1, 2, 0, 0x49, 0xB1, 2, 0, 0x4A });
    try slices(i32, &.{ 700, 640 }, m.stack());
    m.ex.metrics.point_scale = 0x20000;
    try m.run(&.{ 0x00, 0xB1, 2, 0, 0x4A });
    try slices(i32, &.{1280}, m.stack());
    try m.run(&.{ 0x00, 0xB2, 2, 0, 0, 0x14, 0x4A });
    try slices(i32, &.{640}, m.stack());
    try m.run(&.{ 0x00, 0xB1, 2, 44, 0x48 });
    try equal(44, y(&m, 2));
    try m.run(&.{ 0x00, 0xB2, 1, 44, 0, 0x15, 0x48 });
    try equal([2]i32{ 0, 44 }, m.points[0].org[1]);
    try fails(error.Hint, m.run(&.{ 0xB0, 9, 0x46 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x48 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 9, 0, 0x49 }));
    try fails(error.Hint, m.run(&.{ 0xB1, 0, 9, 0x49 }));
}

test "the single width near a distance: a small one below 0 becomes minus the width; MIRP takes it for a control value" {
    var m: support.Machine = undefined;
    machine(&m);
    // A width of 16 with a cut-in of 32: point 5, 10 below point 4 in font units, goes 16 below it.
    m.points[1].orus[5] = .{ 512, 118 };
    try m.run(&.{ 0x00, 0xB3, 5, 16, 32, 4, 0x10, 0x1E, 0x1F, 0xC0 });
    try equal(112, y(&m, 5));
    // A width of 70: control value 1 (64) is within the cut-in, so point 6 goes 70 above point 4.
    try m.run(&.{ 0x00, 0xB4, 6, 1, 70, 32, 4, 0x10, 0x1E, 0x1F, 0xE0 });
    try equal(198, y(&m, 6));
}
