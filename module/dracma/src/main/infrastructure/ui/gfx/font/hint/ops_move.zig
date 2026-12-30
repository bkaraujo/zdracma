//! Instructions that move one point from a reference or to a control value, and that measure points.
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x2E, .last = 0x2F, .run = moveDirect },
    .{ .first = 0x3E, .last = 0x3F, .run = moveIndirect },
    .{ .first = 0xC0, .last = 0xDF, .run = moveRelative },
    .{ .first = 0xE0, .last = 0xFF, .run = moveRelativeIndirect },
    .{ .first = 0x3A, .last = 0x3B, .run = moveStack },
    .{ .first = 0x3C, .last = 0x3C, .run = align_ },
    .{ .first = 0x27, .last = 0x27, .run = alignPoints },
    .{ .first = 0x0F, .last = 0x0F, .run = intersect },
    .{ .first = 0x46, .last = 0x47, .run = coordinate },
    .{ .first = 0x48, .last = 0x48, .run = setCoordinate },
    .{ .first = 0x49, .last = 0x4A, .run = measure },
};

/// The reference point `rp0` in `zp0`.
fn origin(ex: *Exec) Error!usize {
    return try ex.zone(0).point(ex.gs.rp[0]);
}

/// `MDAP`: touches a point, rounding it for an odd opcode; it becomes `rp0` and `rp1`.
fn moveDirect(ex: *Exec) Error!void {
    const z = ex.zone(0);
    const point = try z.point(ex.args()[0]);
    var distance: i32 = 0;
    if (ex.program.opcode & 1 != 0) {
        const current = ex.project(z.cur[point], .{ 0, 0 });
        distance = ex.round(current) -% current;
    }
    ex.move(z, point, distance);
    ex.gs.rp[0] = point;
    ex.gs.rp[1] = point;
}

/// `MIAP`: moves a point to a control value, which also places it in the twilight zone; for an odd opcode, rounded,
/// and kept where it is when the value is more than the cut-in away. The point becomes `rp0` and `rp1`.
fn moveIndirect(ex: *Exec) Error!void {
    const a = ex.args();
    const z = ex.zone(0);
    const point = try z.point(a[0]);
    var distance = ex.cvt[try controlValue(a[1], ex.cvt.len)];
    if (ex.gs.gep[0] == 0) {
        z.org[point] = .{ fixed.mulFix14(distance, ex.gs.freedom[0]), fixed.mulFix14(distance, ex.gs.freedom[1]) };
        z.cur[point] = z.org[point];
    }
    const current = ex.project(z.cur[point], .{ 0, 0 });
    if (ex.program.opcode & 1 != 0) {
        if (@abs(distance -% current) > ex.gs.control_value_cutin) distance = current;
        distance = ex.round(distance);
    }
    ex.move(z, point, distance -% current);
    ex.gs.rp[0] = point;
    ex.gs.rp[1] = point;
}

fn controlValue(value: i32, len: usize) Error!usize {
    if (value < 0 or value >= len) return error.Hint;
    return @intCast(value);
}

/// `MDRP`: keeps a point at its original distance from `rp0`, the flags in its opcode: 16 sets `rp0`, 8 keeps the
/// minimum distance, 4 rounds.
fn moveRelative(ex: *Exec) Error!void {
    const z = ex.zone(1);
    const point = try z.point(ex.args()[0]);
    const reference = try origin(ex);
    const base = ex.zone(0);
    var original = if (ex.gs.gep[0] == 0 or ex.gs.gep[1] == 0)
        ex.dualProject(z.org[point], base.org[reference])
    else
        fixed.mulFix(ex.dualProject(z.orus[point], base.orus[reference]), ex.metrics.point_scale);
    const width = ex.gs.single_width;
    const cutin = ex.gs.single_width_cutin;
    if (cutin > 0 and original < width +% cutin and original > width -% cutin) {
        original = if (original >= 0) width else 0 -% width;
    }
    const distance = settle(ex, original, original);
    ex.move(z, point, distance -% ex.project(z.cur[point], base.cur[reference]));
    ex.gs.rp[1] = ex.gs.rp[0];
    ex.gs.rp[2] = point;
    if (ex.program.opcode & 16 != 0) ex.gs.rp[0] = point;
}

/// `distance` rounded when the opcode asks (4), then at least the minimum distance (8) of the sign of `original`.
fn settle(ex: *const Exec, distance: i32, original: i32) i32 {
    const opcode = ex.program.opcode;
    const rounded = if (opcode & 4 != 0) ex.round(distance) else distance;
    if (opcode & 8 == 0) return rounded;
    const minimum = ex.gs.minimum_distance;
    if (original >= 0) return @max(rounded, minimum);
    return @min(rounded, 0 -% minimum);
}

/// `MIRP`: places a point at a control value's distance from `rp0`, with the flags of `MDRP`; the sign follows the
/// original distance (auto flip), and a value more than the cut-in away from it gives way to it when rounding.
fn moveRelativeIndirect(ex: *Exec) Error!void {
    const a = ex.args();
    const z = ex.zone(1);
    const point = try z.point(a[0]);
    const reference = try origin(ex);
    const base = ex.zone(0);
    var wanted = try singleWidth(ex, a[1]);
    if (ex.gs.gep[1] == 0) {
        const at = base.org[reference];
        const freedom = ex.gs.freedom;
        z.org[point] = .{ at[0] +% fixed.mulFix14(wanted, freedom[0]), at[1] +% fixed.mulFix14(wanted, freedom[1]) };
        z.cur[point] = z.org[point];
    }
    const original = ex.dualProject(z.org[point], base.org[reference]);
    const current = ex.project(z.cur[point], base.cur[reference]);
    if (ex.gs.auto_flip and (original ^ wanted) < 0) wanted = 0 -% wanted;
    const cut = ex.program.opcode & 4 != 0 and ex.gs.gep[0] == ex.gs.gep[1];
    if (cut and @abs(wanted -% original) > ex.gs.control_value_cutin) wanted = original;
    ex.move(z, point, settle(ex, wanted, original) -% current);
    ex.gs.rp[1] = ex.gs.rp[0];
    if (ex.program.opcode & 16 != 0) ex.gs.rp[0] = point;
    ex.gs.rp[2] = point;
}

/// The control value numbered `value`, -1 for none (0); the single width instead when within its cut-in.
fn singleWidth(ex: *const Exec, value: i32) Error!i32 {
    const entry = @as(i64, value) + 1;
    if (entry < 0 or entry > ex.cvt.len) return error.Hint;
    const wanted = if (entry == 0) 0 else ex.cvt[@intCast(entry - 1)];
    const width = ex.gs.single_width;
    if (@abs(wanted -% width) >= ex.gs.single_width_cutin) return wanted;
    return if (wanted >= 0) width else 0 -% width;
}

/// `MSIRP`: places a point at a distance from `rp0`, also in the twilight zone; for an odd opcode it becomes `rp0`.
fn moveStack(ex: *Exec) Error!void {
    const a = ex.args();
    const z = ex.zone(1);
    const point = try z.point(a[0]);
    const reference = try origin(ex);
    const base = ex.zone(0);
    if (ex.gs.gep[1] == 0) {
        z.org[point] = base.org[reference];
        ex.moveOriginal(z, point, a[1]);
        z.cur[point] = z.org[point];
    }
    ex.move(z, point, a[1] -% ex.project(z.cur[point], base.cur[reference]));
    ex.gs.rp[1] = ex.gs.rp[0];
    ex.gs.rp[2] = point;
    if (ex.program.opcode & 1 != 0) ex.gs.rp[0] = point;
}

/// `ALIGNRP`: moves points onto `rp0` along the projection vector.
fn align_(ex: *Exec) Error!void {
    const reference = try origin(ex);
    const points = try ex.looped();
    const z = ex.zone(1);
    const at = ex.zone(0).cur[reference];
    var i = points.len;
    while (i > 0) {
        i -= 1;
        const point = try z.point(points[i]);
        ex.move(z, point, 0 -% ex.project(z.cur[point], at));
    }
}

/// `ALIGNPTS`: moves two points halfway to each other.
fn alignPoints(ex: *Exec) Error!void {
    const a = ex.args();
    const first = ex.zone(1);
    const second = ex.zone(0);
    const p = try first.point(a[0]);
    const q = try second.point(a[1]);
    const distance = @divTrunc(ex.project(second.cur[q], first.cur[p]), 2);
    ex.move(first, p, distance);
    ex.move(second, q, 0 -% distance);
}

/// `ISECT`: puts a point of `zp2` where the line of two points of `zp1` crosses the line of two of `zp0`; at the
/// middle of the four when the lines are nearly parallel.
fn intersect(ex: *Exec) Error!void {
    const a = ex.args();

    const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
    const Zone = state.Zone;
    const lines = [2]*Zone{ ex.zone(1), ex.zone(0) };
    const ends = [4][2]i32{
        lines[0].cur[try lines[0].point(a[1])], lines[0].cur[try lines[0].point(a[2])],
        lines[1].cur[try lines[1].point(a[3])], lines[1].cur[try lines[1].point(a[4])],
    };
    const z = ex.zone(2);
    const point = try z.point(a[0]);
    z.cur[point] = crossing(ends);
    z.flags[point] |= state.touched_x | state.touched_y;
}

/// Where the line `a0 a1` crosses `b0 b1`, as FreeType computes it.
pub fn crossing(ends: [4][2]i32) [2]i32 {
    const a0 = ends[0];
    const a1 = ends[1];
    const b0 = ends[2];
    const b1 = ends[3];
    const da = [2]i32{ a1[0] -% a0[0], a1[1] -% a0[1] };
    const db = [2]i32{ b1[0] -% b0[0], b1[1] -% b0[1] };
    const d = [2]i32{ b0[0] -% a0[0], b0[1] -% a0[1] };
    const discriminant = fixed.mulDiv(da[0], 0 -% db[1], 0x40) +% fixed.mulDiv(da[1], db[0], 0x40);
    const dot = fixed.mulDiv(da[0], db[0], 0x40) +% fixed.mulDiv(da[1], db[1], 0x40);
    if (19 * @as(i64, @abs(discriminant)) > @abs(dot)) {
        const value = fixed.mulDiv(d[0], 0 -% db[1], 0x40) +% fixed.mulDiv(d[1], db[0], 0x40);
        return .{ a0[0] +% fixed.mulDiv(value, da[0], discriminant), a0[1] +% fixed.mulDiv(value, da[1], discriminant) };
    }
    var middle: [2]i32 = undefined;
    for (0..2) |axis| middle[axis] = @divTrunc(a0[axis] +% a1[axis] +% (b0[axis] +% b1[axis]), 4);
    return middle;
}

/// `GC`: the projection of a point of `zp2`, current or, for an odd opcode, original on the dual vector.
fn coordinate(ex: *Exec) Error!void {
    const a = ex.args();
    const z = ex.zone(2);
    const point = try z.point(a[0]);
    a[0] = if (ex.program.opcode & 1 != 0) ex.dualProject(z.org[point], .{ 0, 0 }) else ex.project(z.cur[point], .{ 0, 0 });
}

/// `SCFS`: moves a point of `zp2` to a projection; in the twilight zone, the original point too.
fn setCoordinate(ex: *Exec) Error!void {
    const a = ex.args();
    const z = ex.zone(2);
    const point = try z.point(a[0]);
    ex.move(z, point, a[1] -% ex.project(z.cur[point], .{ 0, 0 }));
    if (ex.gs.gep[2] == 0) z.org[point] = z.cur[point];
}

/// `MD`: the distance from a point of `zp1` to one of `zp0`: current for 0x49; else original, scaled from font units
/// outside the twilight zone.
fn measure(ex: *Exec) Error!void {
    const a = ex.args();
    const near = ex.zone(1);
    const far = ex.zone(0);
    const k = try near.point(a[1]);
    const l = try far.point(a[0]);
    a[0] = if (ex.program.opcode & 1 != 0)
        ex.project(far.cur[l], near.cur[k])
    else if (ex.gs.gep[0] == 0 or ex.gs.gep[1] == 0)
        ex.dualProject(far.org[l], near.org[k])
    else
        fixed.mulFix(ex.dualProject(far.orus[l], near.orus[k]), ex.metrics.point_scale);
}
