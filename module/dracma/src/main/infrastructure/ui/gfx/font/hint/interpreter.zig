//! The TrueType bytecode interpreter: runs the font program (`fpgm`), the control value program (`prep`) and a
//! glyph's instructions, as FreeType's interpreter version 40 does in backward compatibility: points move only in y.
//! Any error (an unknown instruction, an index out of range, a full stack, a loop that does not end) stops the run;
//! the caller then draws the glyph without hinting.
//!
//! The interface of `gfx/font/hint/interpreter/`, for the rest of `gfx/`.
const interpreter = @import("infrastructure/ui/gfx/font/hint/interpreter/interpreter.zig");
pub const length = interpreter.length;
pub const max_instructions = interpreter.max_instructions;
const types = @import("infrastructure/ui/gfx/font/hint/interpreter/types.zig");
pub const Budget = types.Budget;
pub const Call = types.Call;
pub const Def = types.Def;
pub const Entry = types.Entry;
pub const Error = types.Error;
pub const Exec = types.Exec;
pub const Functions = types.Functions;
pub const Metrics = types.Metrics;
pub const Mode = types.Mode;
pub const Op = types.Op;
pub const Program = types.Program;
pub const Range = types.Range;
pub const Stack = types.Stack;
pub const max_calls = types.max_calls;
