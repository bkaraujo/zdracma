//! The functions of `gfx/font/hint/interpreter`; the types name the ones that are their methods.
const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
const types = @import("infrastructure/ui/gfx/font/hint/interpreter/types.zig");
const Def = types.Def;
const Error = types.Error;
const Exec = types.Exec;
const Functions = types.Functions;
const Op = types.Op;
const Range = types.Range;
const ops_flow = @import("infrastructure/ui/gfx/font/hint/ops_flow.zig");
const ops_move = @import("infrastructure/ui/gfx/font/hint/ops_move.zig");
const ops_points = @import("infrastructure/ui/gfx/font/hint/ops_points.zig");
const ops_shift = @import("infrastructure/ui/gfx/font/hint/ops_shift.zig");
const ops_stack = @import("infrastructure/ui/gfx/font/hint/ops_stack.zig");
const ops_state = @import("infrastructure/ui/gfx/font/hint/ops_state.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const Zone = state.Zone;

/// The function numbered `number`: at that index when the numbers are in order, else searched for.
pub fn find(self: *const Functions, number: u32) ?*const Def {
    const defs = self.defs[0..self.count];
    if (number < defs.len and defs[number].number == number) return &defs[number];
    for (defs) |*def| {
        if (def.number == number) return def;
    }
    return null;
}

/// The most instructions one run executes.
pub const max_instructions = 1_000_000;

/// Runs the code of `range` from its start.
pub fn run(self: *Exec, range: Range) Error!void {
    self.program.range = range;
    self.program.initial = range;
    self.program.ip = 0;
    self.program.depth = 0;
    self.stack.top = 0;
    self.mode.iup_x = false;
    self.mode.iup_y = false;
    self.budget.instructions = 0;
    self.budget.loops = 0;
    self.budget.jumps = 0;
    self.budget.limit = loopLimit(self.zones[1].count(), self.cvt.len, self.budget.glyphs);
    self.computeFuncs();
    while (self.program.ip < self.program.code().len) try step(self);
    if (self.program.depth > 0) return error.Hint;
}

fn step(self: *Exec) Error!void {
    const code = self.program.code();
    const opcode = code[self.program.ip];
    self.program.opcode = opcode;
    self.program.length = try length(code, self.program.ip);
    const pops = counts[opcode] >> 4;
    if (self.stack.top < pops) {
        @memset(self.stack.values[0..pops], 0);
        self.stack.args = 0;
    } else self.stack.args = self.stack.top - pops;
    self.stack.new_top = self.stack.args + (counts[opcode] & 15);
    if (self.stack.new_top > self.stack.values.len) return error.Hint;
    self.program.step = true;
    try table[opcode](self);
    self.stack.top = self.stack.new_top;
    if (self.program.step) self.program.ip += self.program.length;
    self.budget.instructions += 1;
    if (self.budget.instructions > max_instructions) return error.Hint;
}

/// The arguments of the current instruction, then room for what it pushes.
pub fn args(self: *Exec) []i32 {
    return self.stack.values[self.stack.args..];
}

/// The points a looping instruction moves, `loop` values below its arguments, which it pops; `loop` goes back to 1.
pub fn looped(self: *Exec) Error![]const i32 {
    const n: usize = @intCast(self.gs.loop);
    self.gs.loop = 1;
    const end = self.stack.args;
    if (end < n) return error.Hint;
    self.stack.new_top = end - n;
    return self.stack.values[end - n .. end];
}

/// The zone of `zp0`, `zp1` or `zp2`.
pub fn zone(self: *Exec, comptime n: u2) *Zone {
    return &self.zones[self.gs.gep[n]];
}

/// The distance from `b` to `a` along the projection vector.
pub fn project(self: *const Exec, a: [2]i32, b: [2]i32) i32 {
    return fixed.dotFix14(.{ a[0] -% b[0], a[1] -% b[1] }, self.gs.projection);
}

/// The same along the dual projection vector, for original points.
pub fn dualProject(self: *const Exec, a: [2]i32, b: [2]i32) i32 {
    return fixed.dotFix14(.{ a[0] -% b[0], a[1] -% b[1] }, self.gs.dual);
}

pub fn round(self: *const Exec, distance: i32) i32 {
    const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");
    return rounding.apply(self.gs.round, self.gs.super, distance);
}

/// Moves `point` along the freedom vector so that its projection grows by `distance`, and marks it touched. In
/// backward compatibility x does not move, nor y once `IUP` ran on both axes.
pub fn move(self: *Exec, z: *Zone, point: usize, distance: i32) void {
    const freedom = self.gs.freedom;
    if (freedom[0] != 0) {
        if (!self.mode.backward) z.cur[point][0] +%= fixed.mulDiv(distance, freedom[0], self.f_dot_p);
        z.flags[point] |= state.touched_x;
    }
    if (freedom[1] != 0) {
        if (!self.frozen()) z.cur[point][1] +%= fixed.mulDiv(distance, freedom[1], self.f_dot_p);
        z.flags[point] |= state.touched_y;
    }
}

/// The same for the original point, untouched.
pub fn moveOriginal(self: *Exec, z: *Zone, point: usize, distance: i32) void {
    for (0..2) |axis| {
        const v = self.gs.freedom[axis];
        if (v != 0) z.org[point][axis] +%= fixed.mulDiv(distance, v, self.f_dot_p);
    }
}

/// Whether, in backward compatibility, `IUP` ran on both axes, which ends all moves.
pub fn frozen(self: *const Exec) bool {
    return self.mode.backward and self.mode.iup_x and self.mode.iup_y;
}

/// The projection of the freedom vector on the projection vector, 1 when nearly perpendicular.
pub fn computeFuncs(self: *Exec) void {
    const p = self.gs.projection;
    const f = self.gs.freedom;
    var dot = if (f[0] == 0x4000) p[0] else if (f[1] == 0x4000) p[1] else (p[0] * f[0] + p[1] * f[1]) >> 14;
    if (@abs(dot) < 0x400) dot = 0x4000;
    self.f_dot_p = dot;
}

/// FreeType's bound on `LOOPCALL` repetitions and backward jumps for `points` points and `cvt` control values.
fn loopLimit(points: usize, cvt: usize, glyphs: u32) u64 {
    const limit: u64 = if (points > 0) @max(50, 10 * points) + @max(50, cvt / 10) else 300 + 22 * @as(u64, cvt);
    return @min(limit, 100 * @as(u64, glyphs));
}

/// Bytes of the instruction at `ip`, its data included; past the code, an error.
pub fn length(code: []const u8, ip: usize) Error!usize {
    const opcode = code[ip];
    const size: usize = switch (opcode) {
        0x40, 0x41 => if (ip + 1 < code.len) 2 + @as(usize, code[ip + 1]) * (opcode - 0x3F) else return error.Hint,
        0xB0...0xB7 => opcode - 0xB0 + 2,
        0xB8...0xBF => (opcode - 0xB8) * 2 + 3,
        else => 1,
    };
    if (ip + size > code.len) return error.Hint;
    return size;
}

/// Values each instruction pops (high nibble) and pushes (low nibble), besides the ones it handles itself.
const counts = [256]u8{
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x02, 0x02, 0x00, 0x50,
    0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x00, 0x00, 0x10, 0x00, 0x10, 0x10, 0x10, 0x10,
    0x12, 0x10, 0x00, 0x22, 0x01, 0x11, 0x10, 0x20, 0x00, 0x10, 0x20, 0x10, 0x10, 0x00, 0x10, 0x10,
    0x00, 0x00, 0x00, 0x00, 0x10, 0x10, 0x10, 0x10, 0x10, 0x00, 0x20, 0x20, 0x00, 0x00, 0x20, 0x20,
    0x00, 0x00, 0x20, 0x11, 0x20, 0x11, 0x11, 0x11, 0x20, 0x21, 0x21, 0x01, 0x01, 0x00, 0x00, 0x10,
    0x21, 0x21, 0x21, 0x21, 0x21, 0x21, 0x11, 0x11, 0x10, 0x00, 0x21, 0x21, 0x11, 0x10, 0x10, 0x10,
    0x21, 0x21, 0x21, 0x21, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11, 0x11,
    0x20, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x20, 0x20, 0x00, 0x00, 0x00, 0x00, 0x10, 0x10,
    0x00, 0x20, 0x20, 0x00, 0x00, 0x10, 0x20, 0x20, 0x11, 0x10, 0x33, 0x21, 0x21, 0x10, 0x20, 0x00,
    0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
    0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07, 0x08,
    0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10,
    0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10, 0x10,
    0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20,
    0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20, 0x20,
};

fn unknown(_: *Exec) Error!void {
    return error.Hint;
}

/// Each opcode's instruction, from the entries of the `ops_` files; the rest are unknown.
const table: [256]Op = blk: {
    var result: [256]Op = @splat(&unknown);
    for (.{ ops_stack.entries, ops_state.entries, ops_flow.entries, ops_move.entries, ops_shift.entries, ops_points.entries }) |entries| {
        for (entries) |entry| {
            for (entry.first..@as(usize, entry.last) + 1) |opcode| result[opcode] = entry.run;
        }
    }
    break :blk result;
};
