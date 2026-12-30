//! Instructions on the graphics state, the control values and the storage: vectors, zones, reference points,
//! rounding, cut-ins, deltas, and what the interpreter tells of itself.
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;
const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x00, .last = 0x05, .run = axes },
    .{ .first = 0x06, .last = 0x09, .run = toLine },
    .{ .first = 0x0A, .last = 0x0B, .run = fromStack },
    .{ .first = 0x0C, .last = 0x0D, .run = get },
    .{ .first = 0x0E, .last = 0x0E, .run = freedomToProjection },
    .{ .first = 0x86, .last = 0x87, .run = dualToLine },
    .{ .first = 0x10, .last = 0x12, .run = reference },
    .{ .first = 0x13, .last = 0x16, .run = zones },
    .{ .first = 0x17, .last = 0x17, .run = loop },
    .{ .first = 0x18, .last = 0x19, .run = roundState },
    .{ .first = 0x3D, .last = 0x3D, .run = roundState },
    .{ .first = 0x7A, .last = 0x7A, .run = roundState },
    .{ .first = 0x7C, .last = 0x7D, .run = roundState },
    .{ .first = 0x76, .last = 0x77, .run = superRound },
    .{ .first = 0x1A, .last = 0x1A, .run = minimumDistance },
    .{ .first = 0x1D, .last = 0x1F, .run = cutIn },
    .{ .first = 0x4D, .last = 0x4E, .run = flip },
    .{ .first = 0x7E, .last = 0x7F, .run = ignored },
    .{ .first = 0x5E, .last = 0x5F, .run = delta },
    .{ .first = 0x42, .last = 0x43, .run = storage },
    .{ .first = 0x44, .last = 0x45, .run = controlValue },
    .{ .first = 0x70, .last = 0x70, .run = controlValue },
    .{ .first = 0x4B, .last = 0x4C, .run = ppem },
    .{ .first = 0x88, .last = 0x88, .run = getInfo },
    .{ .first = 0x8E, .last = 0x8E, .run = instructControl },
    .{ .first = 0x85, .last = 0x85, .run = scanControl },
    .{ .first = 0x8D, .last = 0x8D, .run = scanType },
};

/// `SVTCA`, `SPVTCA` and `SFVTCA`: the y axis for an even opcode, x for an odd one.
fn axes(ex: *Exec) Error!void {
    const opcode = ex.program.opcode;
    const vector: state.Vector = if (opcode & 1 != 0) state.x_axis else state.y_axis;
    if (opcode < 4) {
        ex.gs.projection = vector;
        ex.gs.dual = vector;
    }
    if (opcode & 2 == 0) ex.gs.freedom = vector;
    ex.computeFuncs();
}

/// `SPVTL` and `SFVTL`: along the line from a point of `zp2` to one of `zp1`, or across it for an odd opcode.
fn toLine(ex: *Exec) Error!void {
    const a = ex.args();
    const from = ex.zone(2).cur[try ex.zone(2).point(a[1])];
    const to = ex.zone(1).cur[try ex.zone(1).point(a[0])];
    const vector = along(from, to, ex.program.opcode);
    if (ex.program.opcode < 8) {
        ex.gs.projection = vector;
        ex.gs.dual = vector;
    } else ex.gs.freedom = vector;
    ex.computeFuncs();
}

/// The unit vector from `from` to `to`, turned left for an odd `opcode`; the x axis for two points at one place.
pub fn along(from: [2]i32, to: [2]i32, opcode: u8) state.Vector {
    var dx = to[0] -% from[0];
    var dy = to[1] -% from[1];
    var turned = opcode & 1 != 0;
    if (dx == 0 and dy == 0) {
        dx = 0x4000;
        turned = false;
    }
    if (turned) {
        const x = dx;
        dx = 0 -% dy;
        dy = x;
    }
    return fixed.unit(dx, dy);
}

/// `SDPVTL`: the dual vector from the original points, the projection vector from the current ones.
fn dualToLine(ex: *Exec) Error!void {
    const a = ex.args();
    const from = try ex.zone(2).point(a[1]);
    const to = try ex.zone(1).point(a[0]);
    const opcode = ex.program.opcode;
    const start = ex.zone(2).org[from];
    const finish = ex.zone(1).org[to];
    ex.gs.dual = along(start, finish, opcode);
    // As FreeType: two original points at one place keep the projection vector from turning too.
    const apart = start[0] != finish[0] or start[1] != finish[1];
    ex.gs.projection = along(ex.zone(2).cur[from], ex.zone(1).cur[to], if (apart) opcode else 0);
    ex.computeFuncs();
}

/// `SPVFS` and `SFVFS`: from two 2.14 values; both 0 leave the vector as it was.
fn fromStack(ex: *Exec) Error!void {
    const a = ex.args();
    const x: i16 = @truncate(a[0]);
    const y: i16 = @truncate(a[1]);
    if (fixed.normalize(x, y)) |vector| {
        if (ex.program.opcode == 0x0A) {
            ex.gs.projection = vector;
            ex.gs.dual = vector;
        } else ex.gs.freedom = vector;
    }
    ex.computeFuncs();
}

/// `GPV` and `GFV`.
fn get(ex: *Exec) Error!void {
    const vector = if (ex.program.opcode == 0x0C) ex.gs.projection else ex.gs.freedom;
    @memcpy(ex.args()[0..2], &vector);
}

fn freedomToProjection(ex: *Exec) Error!void {
    ex.gs.freedom = ex.gs.projection;
    ex.computeFuncs();
}

/// `SRP0` to `SRP2`; checked when used.
fn reference(ex: *Exec) Error!void {
    ex.gs.rp[ex.program.opcode - 0x10] = @truncate(@as(u32, @bitCast(ex.args()[0])));
}

/// `SZP0` to `SZP2`, and `SZPS` for the three.
fn zones(ex: *Exec) Error!void {
    const value = ex.args()[0];
    if (value != 0 and value != 1) return error.Hint;
    const zone: u1 = @intCast(value);
    const opcode = ex.program.opcode;
    if (opcode == 0x16) ex.gs.gep = .{ zone, zone, zone } else ex.gs.gep[opcode - 0x13] = zone;
}

/// `SLOOP`: how many times the next looping instruction runs, up to 65535.
fn loop(ex: *Exec) Error!void {
    const value = ex.args()[0];
    if (value < 0) return error.Hint;
    ex.gs.loop = @min(value, 0xFFFF);
}

fn roundState(ex: *Exec) Error!void {
    ex.gs.round = switch (ex.program.opcode) {
        0x18 => .grid,
        0x19 => .half_grid,
        0x3D => .double_grid,
        0x7A => .off,
        0x7C => .up,
        else => .down,
    };
}

/// `SROUND` on a grid of a pixel, `S45ROUND` of √2/2 pixel.
fn superRound(ex: *Exec) Error!void {
    const forty_five = ex.program.opcode == 0x77;
    ex.gs.super = .of(if (forty_five) 0x2D41 else 0x4000, ex.args()[0]);
    ex.gs.round = if (forty_five) .super_45 else .super;
}

fn minimumDistance(ex: *Exec) Error!void {
    ex.gs.minimum_distance = ex.args()[0];
}

/// `SCVTCI`, `SSWCI` and `SSW` (in font units).
fn cutIn(ex: *Exec) Error!void {
    const value = ex.args()[0];
    switch (ex.program.opcode) {
        0x1D => ex.gs.control_value_cutin = value,
        0x1E => ex.gs.single_width_cutin = value,
        else => ex.gs.single_width = fixed.mulFix(value, ex.metrics.scale),
    }
}

fn flip(ex: *Exec) Error!void {
    ex.gs.auto_flip = ex.program.opcode == 0x4D;
}

/// `SANGW` and `AA`, which pop a value and do nothing.
fn ignored(_: *Exec) Error!void {}

/// `SDB` and `SDS` (at most 6).
fn delta(ex: *Exec) Error!void {
    const value = ex.args()[0];
    if (ex.program.opcode == 0x5E) {
        ex.gs.delta_base = @as(u16, @truncate(@as(u32, @bitCast(value))));
        return;
    }
    if (value < 0 or value > 6) return error.Hint;
    ex.gs.delta_shift = value;
}

/// `WS` and `RS`.
fn storage(ex: *Exec) Error!void {
    const a = ex.args();
    const at = try index(a[0], ex.storage.len);
    if (ex.program.opcode == 0x42) ex.storage[at] = a[1] else a[0] = ex.storage[at];
}

/// `WCVTP` (in pixels), `RCVT` and `WCVTF` (in font units).
fn controlValue(ex: *Exec) Error!void {
    const a = ex.args();
    const at = try index(a[0], ex.cvt.len);
    switch (ex.program.opcode) {
        0x44 => ex.cvt[at] = a[1],
        0x45 => a[0] = ex.cvt[at],
        else => ex.cvt[at] = fixed.mulFix(a[1], ex.metrics.scale),
    }
}

/// A place in an array of `len` values; past it, an error.
pub fn index(value: i32, len: usize) Error!usize {
    if (value < 0 or value >= len) return error.Hint;
    return @intCast(value);
}

/// `MPPEM` and `MPS` (the size in points at 72 dpi, 26.6).
fn ppem(ex: *Exec) Error!void {
    const value = ex.metrics.ppem;
    ex.args()[0] = if (ex.program.opcode == 0x4B) value else value * 64;
}

/// Version 40; not rotated, stretched, varied nor grayscale; with subpixel hinting, as FreeType's grayscale
/// ClearType: subpixel positioning, symmetric smoothing and subpixel hinting.
fn getInfo(ex: *Exec) Error!void {
    const a = ex.args();
    const selector = a[0];
    var result: i32 = if (selector & 1 != 0) 40 else 0;
    if (ex.mode.subpixel) {
        const bits = [_][2]i32{ .{ 64, 1 << 13 }, .{ 1024, 1 << 17 }, .{ 2048, 1 << 18 }, .{ 4096, 1 << 19 } };
        for (bits) |bit| {
            if (selector & bit[0] != 0) result |= bit[1];
        }
    }
    a[0] = result;
}

/// `INSTCTRL`: in `prep`, sets or clears a flag (1: no hinting, 2: default graphics state, 4: no backward
/// compatibility); in a glyph, only flag 4, which there ends or restores backward compatibility. As FreeType, a
/// selector or a value it does not know does nothing.
fn instructControl(ex: *Exec) Error!void {
    const a = ex.args();
    const selector = a[1];
    if (selector < 1 or selector > 3) return;
    const flag: u8 = @as(u8, 1) << @intCast(selector - 1);
    if (a[0] != 0 and a[0] != flag) return;
    if (ex.program.initial == .cvt) {
        ex.gs.instruct_control = (ex.gs.instruct_control & ~flag) | @as(u8, @intCast(a[0]));
    } else if (ex.program.initial == .glyph and selector == 3) ex.mode.backward = a[0] != 4;
}

/// `SCANCTRL`: kept, though the rasterizer has no dropout control; never rotated nor stretched.
fn scanControl(ex: *Exec) Error!void {
    const value = ex.args()[0];
    const threshold = value & 0xFF;
    if (threshold == 0xFF or threshold == 0) {
        ex.gs.scan_control = threshold == 0xFF;
        return;
    }
    if (value & 0x100 != 0 and ex.metrics.ppem <= threshold) ex.gs.scan_control = true;
    if (value & 0x800 != 0 and ex.metrics.ppem > threshold) ex.gs.scan_control = false;
}

fn scanType(ex: *Exec) Error!void {
    const value = ex.args()[0];
    if (value >= 0) ex.gs.scan_type = value & 0xFFFF;
}
