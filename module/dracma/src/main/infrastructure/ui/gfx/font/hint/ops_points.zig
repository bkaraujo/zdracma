//! `IUP`, which moves the points no instruction touched along with their neighbours, and the exceptions at one size:
//! `DELTAP` for points and `DELTAC` for control values.
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const Zone = state.Zone;

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x30, .last = 0x31, .run = untouched },
    .{ .first = 0x5D, .last = 0x5D, .run = deltaPoint },
    .{ .first = 0x71, .last = 0x72, .run = deltaPoint },
    .{ .first = 0x73, .last = 0x75, .run = deltaValue },
};

/// `IUP`, in y for 0x30 and x for 0x31: in each contour of the glyph, a point between two touched ones keeps its
/// place relative to them; with one touched point, all move as it did. In backward compatibility, once per axis.
fn untouched(ex: *Exec) Error!void {
    const x = ex.program.opcode & 1 != 0;
    if (!once(ex, x)) return;
    const z = &ex.zones[1];
    const axis: u1 = if (x) 0 else 1;
    const mask = if (x) state.touched_x else state.touched_y;
    var start: usize = 0;
    for (z.ends) |last| {
        const end = @min(@as(usize, last), z.count() - 1);
        contour(.{ .zone = z, .axis = axis }, start, end, mask);
        start = end + 1;
    }
}

/// Whether `IUP` runs: in backward compatibility, until it ran on both axes; it notes the axis.
fn once(ex: *Exec, x: bool) bool {
    if (!ex.mode.backward) return true;
    if (ex.frozen()) return false;
    if (x) ex.mode.iup_x = true else ex.mode.iup_y = true;
    return true;
}

/// The coordinate of a zone's points that `IUP` moves: 0 is x, 1 is y.
const Axis = struct { zone: *Zone, axis: u1 };

/// One contour, the points from `start` to `end`.
fn contour(v: Axis, start: usize, end: usize, mask: u8) void {
    var point = start;
    while (point <= end and v.zone.flags[point] & mask == 0) point += 1;
    if (point > end) return;
    const first = point;
    var last = point;
    point += 1;
    while (point <= end) : (point += 1) {
        if (v.zone.flags[point] & mask == 0) continue;
        between(v, last + 1, point -| 1, last, point);
        last = point;
    }
    if (last == first) return shiftAll(v, start, end, first);
    between(v, last + 1, end, last, first);
    if (first > 0) between(v, start, first - 1, last, first);
}

/// Moves the points from `start` to `end` but `touched` as `touched` moved.
fn shiftAll(v: Axis, start: usize, end: usize, touched: usize) void {
    const a = v.axis;
    const moved = v.zone.cur[touched][a] -% v.zone.org[touched][a];
    for (start..end + 1) |point| {
        if (point != touched) v.zone.cur[point][a] +%= moved;
    }
}

/// Places the points from `start` to `end` between the touched `one` and `other`.
fn between(v: Axis, start: usize, end: usize, one: usize, other: usize) void {
    if (start > end) return;
    const span: Span = .of(v, one, other);
    for (start..end + 1) |point| v.zone.cur[point][v.axis] = span.place(v.zone.org[point][v.axis], v.zone.orus[point][v.axis]);
}

/// Two touched points in order of their font units: where they were, are, and were in font units.
const Span = struct {
    orus: [2]i32,
    org: [2]i32,
    cur: [2]i32,
    /// From font units to the current distance, 16.16; null when the points are at one place.
    scale: ?i32,

    fn of(v: Axis, one: usize, other: usize) Span {
        const a = v.axis;
        const z = v.zone;
        const swap = z.orus[one][a] > z.orus[other][a];
        const low = if (swap) other else one;
        const high = if (swap) one else other;
        const orus = [2]i32{ z.orus[low][a], z.orus[high][a] };
        const cur = [2]i32{ z.cur[low][a], z.cur[high][a] };
        const flat = cur[0] == cur[1] or orus[0] == orus[1];
        const scale = if (flat) null else fixed.divFix(cur[1] -% cur[0], orus[1] -% orus[0]);
        return .{ .orus = orus, .org = .{ z.org[low][a], z.org[high][a] }, .cur = cur, .scale = scale };
    }

    /// Outside the span, by its original place; inside, by its font units.
    fn place(self: Span, org: i32, orus: i32) i32 {
        if (org <= self.org[0]) return org +% (self.cur[0] -% self.org[0]);
        if (org >= self.org[1]) return org +% (self.cur[1] -% self.org[1]);
        const scale = self.scale orelse return self.cur[0];
        return self.cur[0] +% fixed.mulFix(orus -% self.orus[0], scale);
    }
};

/// The distance of a delta exception whose argument names this size, else null: the high nibble of `value` counts
/// sizes from the delta base (and 16 or 32 more for the second and third instruction), the low nibble steps of
/// 1/2^shift pixel, -8 to 8 without 0.
fn delta(ex: *const Exec, value: i32, group: u32) ?i32 {
    const bits: u32 = @bitCast(value);
    const size = ((bits & 0xF0) >> 4) + group * 16 + @as(u32, @bitCast(ex.gs.delta_base));
    if (size != @as(u32, @bitCast(ex.metrics.ppem))) return null;
    var steps = @as(i32, @intCast(bits & 0xF)) - 8;
    if (steps >= 0) steps += 1;
    return steps * (@as(i32, 1) << @intCast(6 - ex.gs.delta_shift));
}

/// The pairs under the count of a delta instruction, which it pops.
fn pairs(ex: *Exec) Error![]const i32 {
    const count = ex.args()[0];
    const end = ex.stack.args;
    if (count < 0 or @as(u64, @intCast(count)) * 2 > end) return error.Hint;
    const n: usize = @intCast(count);
    ex.stack.new_top = end - 2 * n;
    return ex.stack.values[end - 2 * n .. end];
}

/// `DELTAP1` to `DELTAP3`: moves points of `zp0` at one size. In backward compatibility only a point touched in y
/// (any of a composite glyph), and nothing after both `IUP`.
fn deltaPoint(ex: *Exec) Error!void {
    const group: u32 = switch (ex.program.opcode) {
        0x5D => 0,
        0x71 => 1,
        else => 2,
    };
    const values = try pairs(ex);
    const z = ex.zone(0);
    var i = values.len;
    while (i > 0) {
        i -= 2;
        const point = try z.point(values[i + 1]);
        const distance = delta(ex, values[i], group) orelse continue;
        const touched = (ex.mode.composite and ex.gs.freedom[1] != 0) or z.flags[point] & state.touched_y != 0;
        if (!ex.mode.backward or (!(ex.mode.iup_x and ex.mode.iup_y) and touched)) ex.move(z, point, distance);
    }
}

/// `DELTAC1` to `DELTAC3`: changes control values at one size.
fn deltaValue(ex: *Exec) Error!void {
    const group: u32 = ex.program.opcode - 0x73;
    const values = try pairs(ex);
    var i = values.len;
    while (i > 0) {
        i -= 2;
        const value = values[i + 1];
        if (value < 0 or value >= ex.cvt.len) return error.Hint;
        const distance = delta(ex, values[i], group) orelse continue;
        ex.cvt[@intCast(value)] +%= distance;
    }
}
