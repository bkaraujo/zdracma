//! Instructions on the stack: pushing data, moving values, arithmetic, comparisons and rounding.
const std = @import("std");

const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x40, .last = 0x41, .run = pushMany },
    .{ .first = 0xB0, .last = 0xBF, .run = push },
    .{ .first = 0x20, .last = 0x20, .run = dup },
    .{ .first = 0x21, .last = 0x21, .run = pop },
    .{ .first = 0x22, .last = 0x22, .run = clear },
    .{ .first = 0x23, .last = 0x23, .run = swap },
    .{ .first = 0x24, .last = 0x24, .run = depth },
    .{ .first = 0x25, .last = 0x25, .run = copyIndex },
    .{ .first = 0x26, .last = 0x26, .run = moveIndex },
    .{ .first = 0x8A, .last = 0x8A, .run = roll },
    .{ .first = 0x50, .last = 0x55, .run = compare },
    .{ .first = 0x56, .last = 0x57, .run = parity },
    .{ .first = 0x5A, .last = 0x5B, .run = logic },
    .{ .first = 0x5C, .last = 0x5C, .run = not },
    .{ .first = 0x60, .last = 0x67, .run = arithmetic },
    .{ .first = 0x68, .last = 0x6F, .run = round },
    .{ .first = 0x8B, .last = 0x8C, .run = extreme },
};

/// `NPUSHB` and `NPUSHW`: a count, then that many bytes or words.
fn pushMany(ex: *Exec) Error!void {
    const code = ex.program.code();
    const ip = ex.program.ip;
    const count: usize = code[ip + 1];
    if (count > ex.stack.values.len - ex.stack.top) return error.Hint;
    read(ex.args()[0..count], code[ip + 2 ..], ex.program.opcode == 0x41);
    ex.stack.new_top += count;
}

/// `PUSHB` and `PUSHW`: one to eight bytes or words, counted by the opcode.
fn push(ex: *Exec) Error!void {
    const opcode = ex.program.opcode;
    const count: usize = (opcode & 7) + 1;
    read(ex.args()[0..count], ex.program.code()[ex.program.ip + 1 ..], opcode >= 0xB8);
}

/// Bytes, unsigned, or words, signed.
fn read(out: []i32, data: []const u8, words: bool) void {
    for (out, 0..) |*value, n| {
        value.* = if (words) std.mem.readInt(i16, data[2 * n ..][0..2], .big) else data[n];
    }
}

fn dup(ex: *Exec) Error!void {
    const a = ex.args();
    a[1] = a[0];
}

fn pop(_: *Exec) Error!void {}

fn clear(ex: *Exec) Error!void {
    ex.stack.new_top = 0;
}

fn swap(ex: *Exec) Error!void {
    const a = ex.args();
    std.mem.swap(i32, &a[0], &a[1]);
}

fn depth(ex: *Exec) Error!void {
    ex.args()[0] = @intCast(ex.stack.top);
}

/// `CINDEX`: a copy of the value that many places down.
fn copyIndex(ex: *Exec) Error!void {
    const a = ex.args();
    a[0] = ex.stack.values[try below(ex, a[0])];
}

/// `MINDEX`: the value that many places down, moved to the top.
fn moveIndex(ex: *Exec) Error!void {
    const at = try below(ex, ex.args()[0]);
    const values = ex.stack.values[at..ex.stack.args];
    std.mem.rotate(i32, values, 1);
}

/// The place of the value `n` places down from the arguments; out of the stack, an error.
fn below(ex: *const Exec, n: i32) Error!usize {
    if (n <= 0 or n > ex.stack.args) return error.Hint;
    return ex.stack.args - @as(usize, @intCast(n));
}

/// The third value to the top, the other two down.
fn roll(ex: *Exec) Error!void {
    const a = ex.args();
    const third = a[0];
    a[0] = a[1];
    a[1] = a[2];
    a[2] = third;
}

fn compare(ex: *Exec) Error!void {
    const a = ex.args();
    a[0] = @intFromBool(switch (ex.program.opcode) {
        0x50 => a[0] < a[1],
        0x51 => a[0] <= a[1],
        0x52 => a[0] > a[1],
        0x53 => a[0] >= a[1],
        0x54 => a[0] == a[1],
        else => a[0] != a[1],
    });
}

/// `ODD` and `EVEN`, of the value rounded in the round state.
fn parity(ex: *Exec) Error!void {
    const a = ex.args();
    const wanted: i32 = if (ex.program.opcode == 0x56) 64 else 0;
    a[0] = @intFromBool(ex.round(a[0]) & 127 == wanted);
}

fn logic(ex: *Exec) Error!void {
    const a = ex.args();
    const both = a[0] != 0 and a[1] != 0;
    const either = a[0] != 0 or a[1] != 0;
    a[0] = @intFromBool(if (ex.program.opcode == 0x5A) both else either);
}

fn not(ex: *Exec) Error!void {
    const a = ex.args();
    a[0] = @intFromBool(a[0] == 0);
}

/// `ADD` to `CEILING`, in 26.6; dividing by 0 is an error.
fn arithmetic(ex: *Exec) Error!void {
    const a = ex.args();

    const fixed = @import("infrastructure/ui/gfx/font/hint/fixed.zig");
    a[0] = switch (ex.program.opcode) {
        0x60 => a[0] +% a[1],
        0x61 => a[0] -% a[1],
        0x62 => if (a[1] == 0) return error.Hint else fixed.mulDivNoRound(a[0], 64, a[1]),
        0x63 => fixed.mulDiv(a[0], a[1], 64),
        0x64 => if (a[0] < 0) 0 -% a[0] else a[0],
        0x65 => 0 -% a[0],
        0x66 => fixed.floor(a[0]),
        else => fixed.ceiling(a[0]),
    };
}

/// `ROUND` in the round state; `NROUND` keeps the value.
fn round(ex: *Exec) Error!void {
    const a = ex.args();

    const rounding = @import("infrastructure/ui/gfx/font/hint/round.zig");
    a[0] = if (ex.program.opcode < 0x6C) ex.round(a[0]) else rounding.apply(.off, .{}, a[0]);
}

/// `MAX` and `MIN`.
fn extreme(ex: *Exec) Error!void {
    const a = ex.args();
    a[0] = if (ex.program.opcode == 0x8B) @max(a[0], a[1]) else @min(a[0], a[1]);
}
