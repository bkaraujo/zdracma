//! The types of `lang/scss`. The functions are in the other files of the directory; a type names the ones that are its
//! methods, so that `evaluator.run()` reaches `evaluator.zig`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const evaluators = @import("lang/scss/evaluator.zig");
const expressions = @import("lang/scss/expression.zig");
const sheets = @import("lang/scss/sheets.zig");
const values = @import("lang/scss/value.zig");

/// What can be wrong in a sheet. The place is in the `Position` the compiler keeps.
pub const Error = error{
    OutOfMemory,
    /// Not closed, or not where it can be.
    Syntax,
    /// Sass has it, this subset doesn't.
    Unsupported,
    /// A value of another kind was expected.
    WrongType,
    IncompatibleUnits,
    DivisionByZero,
    UnknownVariable,
    UnknownFunction,
    UnknownMixin,
    /// A namespace no `@use` made.
    UnknownModule,
    /// More, fewer or other arguments than the parameters.
    WrongArguments,
    OutOfRange,
    /// Rules or calls too deep one inside the other.
    TooDeep,
    /// More statements run than a sheet needs: a loop that doesn't end.
    TooLong,
    /// A file that uses itself.
    CircularUse,
    FileNotFound,
    ReadFailed,
    /// A declaration out of any rule.
    OutsideRule,
};

/// Where in the sheets.
pub const Position = struct { file: []const u8 = "", line: usize = 0 };

/// Where sheets come from, by their name (`/` between folders); null when there is none of that name.
pub const Source = struct {
    context: *anyopaque,
    call: *const fn (context: *anyopaque, a: Allocator, name: []const u8) anyerror!?[]const u8,

    pub const read = sheets.ask;
};

/// `inner` with the sheets compiled.
pub const Sheets = struct {
    inner: Source,
    /// Where the last error of a sheet was.
    position: Position = .{},

    pub const source = sheets.source;
};

// The statements.

/// A statement, with the line it begins on, from 1. Its texts are slices of the source without comments.
pub const Node = struct {
    line: usize,
    kind: union(enum) {
        /// `name: value;`
        declaration: struct { name: []const u8, value: []const u8 },
        /// `$name: value !default !global;`
        variable: struct { name: []const u8, value: []const u8, default: bool, global: bool },
        /// `selector { … }`
        rule: struct { selector: []const u8, body: []const Node },
        /// `@name prelude;` or, with a body, `@name prelude { … }`
        at: struct { name: []const u8, prelude: []const u8, body: ?[]const Node },
    },
};

/// Reads the statements from `at` on. `line` is the one of the caller, moved along so that on an error it says where.
pub const Parser = struct {
    a: Allocator,
    text: []const u8,
    line: *usize,
    at: usize = 0,
    depth: usize = 0,
};

// The values.

/// A number and its unit, `%` included; empty when it has none.
pub const Number = struct { value: f64, unit: []const u8 = "" };

/// Channels from 0 to 255, `alpha` from 0 to 1. `text` is how it was written, while nothing changes it.
pub const Color = struct { r: f64, g: f64, b: f64, alpha: f64 = 1, text: []const u8 = "" };

/// `quote` is the mark around it; zero, none. The bytes are as written, escapes included.
pub const Text = struct { bytes: []const u8, quote: u8 = 0 };

/// Values separated by commas or, with `comma` off, by spaces.
pub const List = struct { items: []const Value, comma: bool };

/// A key of a map and its value.
pub const Entry = struct { key: Value, value: Value };

/// What an expression results in. It owns nothing: its slices are of the sheet or of the allocator of the evaluation.
pub const Value = union(enum) {
    number: Number,
    color: Color,
    text: Text,
    list: List,
    map: []const Entry,
    boolean: bool,
    /// `null`: a declaration with it is left out.
    none,

    pub const plain = values.plain;
    pub const truthy = values.truthy;
    pub const items = values.items;
};

/// The code of a function of Sass. Null: with these arguments it is the function of CSS.
pub const Call = *const fn (a: Allocator, given: []const Value) Error!?Value;

/// A function by its two names, empty when it doesn't have one; it takes from `least` to `most` arguments.
pub const Function = struct { module: []const u8, global: []const u8 = "", least: usize, most: usize, call: Call };

/// Reads one expression, `text`, from `at` on. The variables and functions come from `frame`; `host` runs the calls and
/// limits how deep they go.
pub const Expression = struct {
    text: []const u8,
    host: *Evaluator,
    frame: *const Frame,
    at: usize = 0,

    pub const whole = expressions.whole;
};

// The evaluation.

/// What a sheet declares, by name and in order.
pub fn Named(comptime T: type) type {
    return std.array_hash_map.String(T);
}

/// The variables of a block. Those of a `flow` one (`@if`, `@each`, `@for`) reach the globals: assigning one there changes it.
pub const Scope = struct { names: Named(Value) = .empty, parent: ?*Scope = null, flow: bool = false };

/// A mixin or a function: `parameters` as written between its parentheses; it runs in `module`, the sheet that has it.
pub const Callable = struct { parameters: []const u8, body: []const Node, module: *Module };

/// What `@use` names: another sheet or a module of Sass.
pub const Space = union(enum) { file: *Module, sass: []const u8 };

/// A sheet, with what it declares.
pub const Module = struct {
    file: []const u8,
    global: Scope = .{},
    mixins: Named(Callable) = .empty,
    functions: Named(Callable) = .empty,
    spaces: Named(Space) = .empty,
    /// Those of `@use … as *`.
    merged: std.ArrayList(*Module) = .empty,
    loading: bool = true,
};

/// A block of the CSS: two of the same text are not the same block.
pub const Element = struct { text: []const u8, id: usize };

/// The block of an `@include`, which runs where it was written.
pub const Content = struct { body: []const Node, frame: *const Frame };

/// Where a statement runs.
pub const Frame = struct {
    module: *Module,
    scope: *Scope,
    /// The at-rules around it.
    path: []const Element = &.{},
    /// The selectors of the rule around it; none out of one.
    selectors: []const []const u8 = &.{},
    /// The block of these selectors.
    rule: usize = 0,
    content: ?*const Content = null,
};

/// What is replaced in a text: `#{…}` only, or `$name` too.
pub const Filling = enum { interpolations, all };

/// Runs a sheet and those it uses into `out`. It frees nothing: `a` should be an arena. `position` follows the
/// statement being run, so that on an error it says where.
pub const Evaluator = struct {
    a: Allocator,
    source: Source,
    position: *Position,
    out: std.ArrayList(u8) = .empty,
    /// The blocks open in `out`.
    open: std.ArrayList(Element) = .empty,
    modules: Named(*Module) = .empty,
    blocks: usize = 0,
    depth: usize = 0,
    steps: usize = 0,

    pub const run = evaluators.run;
    pub const enter = evaluators.enter;
    pub const leave = evaluators.leave;
    pub const value = evaluators.value;
    pub const variable = evaluators.variable;
    pub const filled = evaluators.filled;
    pub const callFunction = evaluators.callFunction;
};
