//! Instructions that change where the code runs: tests, jumps, functions and calls.
const machine = @import("infrastructure/ui/gfx/font/hint/interpreter.zig");
const Error = machine.Error;
const Exec = machine.Exec;

/// The opcodes of these instructions, for the table of `interpreter.zig`.
pub const entries = [_]machine.Entry{
    .{ .first = 0x58, .last = 0x58, .run = test_ },
    .{ .first = 0x1B, .last = 0x1B, .run = otherwise },
    .{ .first = 0x59, .last = 0x59, .run = end },
    .{ .first = 0x1C, .last = 0x1C, .run = jump },
    .{ .first = 0x78, .last = 0x79, .run = jumpIf },
    .{ .first = 0x2C, .last = 0x2C, .run = define },
    .{ .first = 0x2D, .last = 0x2D, .run = endDefinition },
    .{ .first = 0x2B, .last = 0x2B, .run = call },
    .{ .first = 0x2A, .last = 0x2A, .run = loopCall },
};

/// `IF`: one found while skipping opens a nested block.
const opcode_if = 0x58;
/// `ELSE`: where a false `IF` goes on, when it is its own.
const opcode_else = 0x1B;
/// `EIF`: the end of an `IF`.
const opcode_eif = 0x59;

/// Goes to the next instruction without running the current one; past the code, an error.
fn skip(ex: *Exec) Error!void {
    const program = &ex.program;
    program.ip += program.length;
    const code = program.code();
    if (program.ip >= code.len) return error.Hint;
    program.opcode = code[program.ip];
    program.length = try machine.length(code, program.ip);
}

/// `IF`: when false, goes on after its `ELSE` or, without one, its `EIF`.
fn test_(ex: *Exec) Error!void {
    if (ex.args()[0] != 0) return;
    var depth: usize = 1;
    while (true) {
        try skip(ex);
        switch (ex.program.opcode) {
            opcode_if => depth += 1,
            opcode_else => if (depth == 1) return,
            opcode_eif => {
                depth -= 1;
                if (depth == 0) return;
            },
            else => {},
        }
    }
}

/// `ELSE`, reached after a true `IF`: goes on after the `EIF`.
fn otherwise(ex: *Exec) Error!void {
    var depth: usize = 1;
    while (depth > 0) {
        try skip(ex);
        switch (ex.program.opcode) {
            opcode_if => depth += 1,
            opcode_eif => depth -= 1,
            else => {},
        }
    }
}

fn end(_: *Exec) Error!void {}

/// `JMPR`: moves by a signed count of bytes; never 0 with nothing else on the stack (it would never end), never
/// before the code nor past the end of the function it is in. Backward jumps count against the budget.
fn jump(ex: *Exec) Error!void {
    const offset = ex.args()[0];
    if (offset == 0 and ex.stack.args == 0) return error.Hint;
    const program = &ex.program;
    const target = @as(i64, @intCast(program.ip)) + offset;
    if (target < 0) return error.Hint;
    program.ip = @intCast(target);
    if (program.depth > 0 and program.ip > program.calls[program.depth - 1].def.end) return error.Hint;
    program.step = false;
    if (offset < 0) {
        ex.budget.jumps += 1;
        if (ex.budget.jumps > ex.budget.limit) return error.Hint;
    }
}

/// `JROT` and `JROF`: jumps when the value is true, or false.
fn jumpIf(ex: *Exec) Error!void {
    const a = ex.args();
    if ((a[1] != 0) == (ex.program.opcode == 0x78)) try jump(ex);
}

/// `FDEF`: records the function up to its `ENDF`, only in the font and control value programs.
fn define(ex: *Exec) Error!void {
    if (ex.program.initial == .glyph) return error.Hint;
    const value = ex.args()[0];
    if (value < 0 or value > 0xFFFF) return error.Hint;
    const def = try slot(ex.functions, @intCast(value));
    def.* = .{ .number = @intCast(value), .range = ex.program.range, .start = ex.program.ip + 1 };
    while (true) {
        try skip(ex);
        switch (ex.program.opcode) {
            0x2C, 0x89 => return error.Hint,
            0x2D => break,
            else => {},
        }
    }
    def.end = ex.program.ip;
}

/// The function numbered `number`, to define again, or a new one while there is room.
fn slot(functions: *machine.Functions, number: u16) Error!*machine.Def {
    for (functions.defs[0..functions.count]) |*def| {
        if (def.number == number) return def;
    }
    if (functions.count == functions.defs.len) return error.Hint;
    functions.count += 1;
    return &functions.defs[functions.count - 1];
}

/// `ENDF`: runs the function again while a `LOOPCALL` asks, else goes back to the caller.
fn endDefinition(ex: *Exec) Error!void {
    const program = &ex.program;
    if (program.depth == 0) return error.Hint;
    const top = &program.calls[program.depth - 1];
    top.count -= 1;
    program.step = false;
    if (top.count > 0) {
        program.ip = top.def.start;
        return;
    }
    program.depth -= 1;
    program.range = top.range;
    program.ip = top.ip;
}

fn call(ex: *Exec) Error!void {
    try enter(ex, try find(ex, ex.args()[0]), 1);
}

/// `LOOPCALL`: calls a function a count of times, none for a count under 1.
fn loopCall(ex: *Exec) Error!void {
    const a = ex.args();
    const def = try find(ex, a[1]);
    const count = a[0];
    if (count <= 0) return;
    ex.budget.loops += @intCast(count);
    if (ex.budget.loops > ex.budget.limit) return error.Hint;
    try enter(ex, def, count);
}

fn find(ex: *Exec, number: i32) Error!*const machine.Def {
    if (number < 0) return error.Hint;
    return ex.functions.find(@intCast(number)) orelse error.Hint;
}

fn enter(ex: *Exec, def: *const machine.Def, count: i32) Error!void {
    const program = &ex.program;
    if (program.depth == machine.max_calls) return error.Hint;
    program.calls[program.depth] = .{ .range = program.range, .ip = program.ip + 1, .count = count, .def = def };
    program.depth += 1;
    program.range = def.range;
    program.ip = def.start;
    program.step = false;
}
