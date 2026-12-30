//! Instructions that shift points by how far a reference point moved or by a distance, interpolate them between two
//! references, and change their flags.
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const Zone = state.Zone;

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x32, .last = 0x33, .run = shiftPoints },
    .{ .first = 0x34, .last = 0x35, .run = shiftContour },
    .{ .first = 0x36, .last = 0x37, .run = shiftZone },
    .{ .first = 0x38, .last = 0x38, .run = shiftPixels },
    .{ .first = 0x39, .last = 0x39, .run = interpolate },
    .{ .first = 0x29, .last = 0x29, .run = untouch },
    .{ .first = 0x80, .last = 0x80, .run = flipPoints },
    .{ .first = 0x81, .last = 0x82, .run = flipRange },
};

/// How far the reference point moved (`rp1` in `zp0` for an odd opcode, else `rp2` in `zp1`), along the freedom
/// vector, and where it is.
const Shift = struct { delta: [2]i32, zone: *const Zone, point: usize };

fn displacement(ex: *Exec) Error!Shift {
    const odd = ex.program.opcode & 1 != 0;
    const z = if (odd) ex.zone(0) else ex.zone(1);
    const point = try z.point(ex.gs.rp[if (odd) 1 else 2]);
    const d = ex.project(z.cur[point], z.org[point]);
    const freedom = ex.gs.freedom;
    return .{ .delta = .{ fixed.mulDiv(d, freedom[0], ex.f_dot_p), fixed.mulDiv(d, freedom[1], ex.f_dot_p) }, .zone = z, .point = point };
}

/// Moves a point of `zp2` by `delta` on the axes the freedom vector has, as `move` does: x not in backward
/// compatibility, y not after both `IUP`; `touch` marks it.
fn shift(ex: *Exec, point: usize, delta: [2]i32, touch: bool) void {
    const z = ex.zone(2);
    const freedom = ex.gs.freedom;
    if (freedom[0] != 0) {
        if (!ex.mode.backward) z.cur[point][0] +%= delta[0];
        if (touch) z.flags[point] |= state.touched_x;
    }
    if (freedom[1] != 0) {
        if (!ex.frozen()) z.cur[point][1] +%= delta[1];
        if (touch) z.flags[point] |= state.touched_y;
    }
}

/// `SHP`.
fn shiftPoints(ex: *Exec) Error!void {
    const reference = try displacement(ex);
    const points = try ex.looped();
    var i = points.len;
    while (i > 0) {
        i -= 1;
        shift(ex, try ex.zone(2).point(points[i]), reference.delta, true);
    }
}

/// `SHC`: all points of a contour of `zp2` (in the twilight zone, contour 0, all its points) but the reference.
fn shiftContour(ex: *Exec) Error!void {
    const z = ex.zone(2);
    const twilight = ex.gs.gep[2] == 0;
    const contour: u16 = @truncate(@as(u32, @bitCast(ex.args()[0])));
    if (contour >= if (twilight) 1 else z.ends.len) return error.Hint;
    const reference = try displacement(ex);
    const start: usize = if (contour == 0) 0 else @as(usize, z.ends[contour - 1]) + 1;
    const limit: usize = if (twilight) z.count() else @as(usize, z.ends[contour]) + 1;
    shiftRange(ex, reference, .{ start, limit }, true);
}

/// `SHZ`: all points of `zp2` (as FreeType, whatever zone the value names), but the reference, untouched.
fn shiftZone(ex: *Exec) Error!void {
    const value = ex.args()[0];
    if (value != 0 and value != 1) return error.Hint;
    const reference = try displacement(ex);
    const z = ex.zone(2);
    const ends = z.ends;
    const limit: usize = if (ex.gs.gep[2] == 0) z.count() else if (ends.len > 0) @as(usize, ends[ends.len - 1]) + 1 else 0;
    shiftRange(ex, reference, .{ 0, limit }, false);
}

/// The points of `zp2` in `range` but the reference.
fn shiftRange(ex: *Exec, reference: Shift, range: [2]usize, touch: bool) void {
    const z = ex.zone(2);
    for (range[0]..@min(range[1], z.count())) |point| {
        if (reference.zone != z or reference.point != point) shift(ex, point, reference.delta, touch);
    }
}

/// `SHPIX`: points of `zp2` by a distance along the freedom vector. In backward compatibility only in y, and only
/// a point already touched in y, any point of a composite glyph or of the twilight zone, until both `IUP`.
fn shiftPixels(ex: *Exec) Error!void {
    const amount = ex.args()[0];
    const freedom = ex.gs.freedom;
    const delta = [2]i32{ fixed.mulFix14(amount, freedom[0]), fixed.mulFix14(amount, freedom[1]) };
    const twilight = ex.gs.gep[0] == 0 or ex.gs.gep[1] == 0 or ex.gs.gep[2] == 0;
    const points = try ex.looped();
    var i = points.len;
    while (i > 0) {
        i -= 1;
        const z = ex.zone(2);
        const point = try z.point(points[i]);
        if (!ex.mode.backward) {
            shift(ex, point, delta, true);
        } else if (twilight or (!(ex.mode.iup_x and ex.mode.iup_y) and movable(ex, z.flags[point]))) {
            shift(ex, point, .{ 0, delta[1] }, true);
        }
    }
}

fn movable(ex: *const Exec, flags: u8) bool {
    return (ex.mode.composite and ex.gs.freedom[1] != 0) or flags & state.touched_y != 0;
}

/// `IP`: keeps points of `zp2` at their original place relative to `rp1` (in `zp0`) and `rp2` (in `zp1`), scaling
/// the original range to the current one; outside the twilight zone, from the points in font units.
fn interpolate(ex: *Exec) Error!void {
    const twilight = ex.gs.gep[0] == 0 or ex.gs.gep[1] == 0 or ex.gs.gep[2] == 0;
    const low = ex.zone(0);
    const high = ex.zone(1);
    const first = try low.point(ex.gs.rp[1]);
    const second = try high.point(ex.gs.rp[2]);
    const base = if (twilight) low.org[first] else low.orus[first];
    const old_range = ex.dualProject(if (twilight) high.org[second] else high.orus[second], base);
    const cur_range = ex.project(high.cur[second], low.cur[first]);
    const points = try ex.looped();
    var i = points.len;
    while (i > 0) {
        i -= 1;
        const z = ex.zone(2);
        const point = try z.point(points[i]);
        const original = ex.dualProject(if (twilight) z.org[point] else z.orus[point], base);
        const current = ex.project(z.cur[point], low.cur[first]);
        ex.move(z, point, scaled(original, old_range, cur_range) -% current);
    }
}

/// `distance` from a range to another, as FreeType: unchanged when the old range is 0.
fn scaled(distance: i32, old_range: i32, cur_range: i32) i32 {
    if (distance == 0) return 0;
    if (old_range == 0) return distance;
    return fixed.mulDiv(distance, cur_range, old_range);
}

/// `UTP`: unmarks a point of `zp0` on the axes the freedom vector has.
fn untouch(ex: *Exec) Error!void {
    const z = ex.zone(0);
    const point = try z.point(ex.args()[0]);
    var mask: u8 = 0xFF;
    if (ex.gs.freedom[0] != 0) mask &= ~state.touched_x;
    if (ex.gs.freedom[1] != 0) mask &= ~state.touched_y;
    z.flags[point] &= mask;
}

/// `FLIPPT`: makes points of the glyph on the curve off it, and the other way; nothing after both `IUP`.
fn flipPoints(ex: *Exec) Error!void {
    // As FreeType: after both `IUP` the points stay on the stack.
    if (ex.frozen()) {
        ex.gs.loop = 1;
        return;
    }
    const points = try ex.looped();
    const z = &ex.zones[1];
    for (points) |value| z.flags[try z.point(value)] ^= state.on_curve;
}

/// `FLIPRGON` and `FLIPRGOFF`: a range of points of the glyph on or off the curve.
fn flipRange(ex: *Exec) Error!void {
    if (ex.frozen()) return;
    const a = ex.args();
    const z = &ex.zones[1];
    const high = try z.point(a[1]);
    const low = try z.point(a[0]);
    for (low..@as(usize, high) + 1) |point| {
        if (ex.program.opcode == 0x81) z.flags[point] |= state.on_curve else z.flags[point] &= ~state.on_curve;
    }
}
