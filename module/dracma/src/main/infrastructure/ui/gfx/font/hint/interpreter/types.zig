//! The types of `gfx/font/hint/interpreter`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const interpreter = @import("infrastructure/ui/gfx/font/hint/interpreter/interpreter.zig");
const programs = @import("infrastructure/ui/gfx/font/hint/interpreter/program.zig");
const state = @import("infrastructure/ui/gfx/font/hint/state.zig");
const Zone = state.Zone;

/// Any reason to stop a run: the caller only needs to know that the glyph is drawn without hinting.
pub const Error = error{Hint};

/// Where code comes from: the font program, the control value program or a glyph.
pub const Range = enum { font, cvt, glyph };

/// A function, from `FDEF` to its `ENDF`.
pub const Def = struct { number: u16 = 0, range: Range = .font, start: usize = 0, end: usize = 0 };

/// The functions the font program defined, up to `maxp`'s count.
pub const Functions = struct {
    defs: []Def,
    count: usize = 0,

    pub const find = interpreter.find;
};

/// The most nested calls.
pub const max_calls = 32;

/// A call in progress: where to go back to (`range` and `ip`), the function and how many runs of it remain.
pub const Call = struct { range: Range, ip: usize, count: i32, def: *const Def };

/// The code and where it is running: `codes` by `Range`, `ip` and `length` in bytes, `depth` the calls in progress.
pub const Program = struct {
    codes: [3][]const u8 = .{ &.{}, &.{}, &.{} },
    range: Range = .font,
    /// The range the run started in.
    initial: Range = .font,
    ip: usize = 0,
    opcode: u8 = 0,
    /// Bytes of the current instruction, its data included.
    length: usize = 1,
    /// Whether to go past the instruction once it ran; jumps and calls set the place themselves.
    step: bool = true,
    calls: [max_calls]Call = undefined,
    depth: usize = 0,

    pub const code = programs.code;
};

/// Values in `values[0..top]`; an instruction reads its arguments from `args` and leaves `new_top`.
pub const Stack = struct {
    values: []i32,
    top: usize = 0,
    args: usize = 0,
    new_top: usize = 0,
};

/// `ppem`, the pixels per em; `scale` turns font units into 26.6 (16.16); `point_scale` is the scale of the points'
/// `orus`, 1 for a composite glyph, whose `orus` are its already hinted points.
pub const Metrics = struct { ppem: i32 = 0, scale: i32 = 0, point_scale: i32 = 0 };

/// How the run treats points: `iup_x` and `iup_y` are set once `IUP` ran on that axis.
pub const Mode = struct {
    composite: bool = false,
    /// Backward compatibility: x does not move, nor y after both `IUP`.
    backward: bool = true,
    iup_x: bool = false,
    iup_y: bool = false,
    /// Whether `GETINFO` tells of subpixel hinting (FreeType's second run of `prep`, and the glyphs).
    subpixel: bool = true,
};

/// Bounds on loops: calls repeated by `LOOPCALL` and backward jumps, from the points and the control values.
pub const Budget = struct {
    glyphs: u32 = 0xFFFF,
    instructions: u32 = 0,
    loops: u64 = 0,
    jumps: u64 = 0,
    limit: u64 = 0,
};

/// The state of a run. The slices and the functions are the `Hinter`'s; what one glyph changes is a copy.
pub const Exec = struct {
    program: Program = .{},
    stack: Stack,
    functions: *Functions,
    gs: state.GraphicsState = .{},
    f_dot_p: i32 = 0x4000,
    /// The twilight zone and the glyph's.
    zones: [2]Zone,
    cvt: []i32,
    storage: []i32,
    metrics: Metrics = .{},
    mode: Mode = .{},
    budget: Budget = .{},

    pub const run = interpreter.run;
    pub const args = interpreter.args;
    pub const looped = interpreter.looped;
    pub const zone = interpreter.zone;
    pub const project = interpreter.project;
    pub const dualProject = interpreter.dualProject;
    pub const round = interpreter.round;
    pub const move = interpreter.move;
    pub const moveOriginal = interpreter.moveOriginal;
    pub const frozen = interpreter.frozen;
    pub const computeFuncs = interpreter.computeFuncs;
};

/// An instruction: it reads its arguments from the stack of the `Exec` and leaves there what it pushes.
pub const Op = *const fn (*Exec) Error!void;

/// The instructions from `first` to `last` run `run`.
pub const Entry = struct { first: u8, last: u8, run: Op };
