//! Runs the statements of a sheet and writes the CSS they make: variables by scope, nested rules put together with
//! their parents, `@media` and the like brought out of the rules, mixins, functions, conditions, loops and `@use`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Source = @import("lang/scss.zig").Source;
const parser = @import("lang/scss_parser.zig");
const Node = parser.Node;
const texts = @import("lang/scss_text.zig");
const Error = texts.Error;
const values = @import("lang/scss_value.zig");
const Value = values.Value;

/// Calls and expressions one inside the other.
const max_depth = 200;
/// Statements and turns of loops of a whole sheet.
const max_steps = 1_000_000;

fn Named(comptime T: type) type {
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
const Element = struct { text: []const u8, id: usize };

/// The block of an `@include`, which runs where it was written.
const Content = struct { body: []const Node, frame: *const Frame };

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

/// The at-rules that go inside a rule: the rule is written inside them.
const conditional = [_][]const u8{ "media", "supports", "container", "layer" };
/// Those of Sass this subset doesn't have.
const refused = [_][]const u8{ "extend", "forward", "while", "at-root", "debug", "warn", "error" };

/// Runs a sheet and those it uses into `out`. It frees nothing: `a` should be an arena. `position` follows the
/// statement being run, so that on an error it says where.
pub const Evaluator = struct {
    a: Allocator,
    source: Source,
    position: *texts.Position,
    out: std.ArrayList(u8) = .empty,
    /// The blocks open in `out`.
    open: std.ArrayList(Element) = .empty,
    modules: Named(*Module) = .empty,
    blocks: usize = 0,
    depth: usize = 0,
    steps: usize = 0,

    /// The CSS of the sheet `name`, whose text is `text`.
    pub fn run(self: *Evaluator, name: []const u8, text: []const u8) Error![]const u8 {
        _ = try self.load(name, text);
        try self.closeTo(0);
        return self.out.items;
    }

    fn load(self: *Evaluator, name: []const u8, text: []const u8) Error!*Module {
        const module = try self.a.create(Module);
        module.* = .{ .file = name };
        try self.modules.put(self.a, name, module);
        const from = self.position.*;
        self.position.file = name;
        const adapted = if (std.mem.endsWith(u8, name, ".sass")) try @import("lang/sass.zig").braced(self.a, text, &self.position.line) else text;
        const nodes = try parser.parse(self.a, adapted, &self.position.line);
        _ = try self.block(&.{ .module = module, .scope = &module.global }, nodes);
        module.loading = false;
        self.position.* = from;
        return module;
    }

    pub fn enter(self: *Evaluator) Error!void {
        if (self.depth == max_depth) return error.TooDeep;
        self.depth += 1;
    }

    pub fn leave(self: *Evaluator) void {
        self.depth -= 1;
    }

    fn step(self: *Evaluator) Error!void {
        if (self.steps == max_steps) return error.TooLong;
        self.steps += 1;
    }

    /// Runs the statements in order; what `@return` answers ends them.
    fn block(self: *Evaluator, frame: *const Frame, nodes: []const Node) Error!?Value {
        try self.enter();
        defer self.leave();
        // Whether the `@else` ahead runs; null after anything else.
        var pending: ?bool = null;
        for (nodes) |node| {
            try self.step();
            self.position.* = .{ .file = frame.module.file, .line = node.line };
            if (try self.statement(frame, node, &pending)) |result| return result;
        }
        return null;
    }

    fn statement(self: *Evaluator, frame: *const Frame, node: Node, pending: *?bool) Error!?Value {
        const before = pending.*;
        pending.* = null;
        switch (node.kind) {
            .declaration => |it| try self.declare(frame, it.name, it.value),
            .variable => |it| try self.assign(frame, it),
            .rule => |it| try self.rule(frame, it.selector, it.body),
            .at => |it| {
                const first = std.mem.eql(u8, it.name, "if");
                if (!first and !std.mem.eql(u8, it.name, "else")) return self.atRule(frame, it.name, it.prelude, it.body);
                const nodes = it.body orelse return error.Syntax;
                const runs = try self.condition(frame, it.name, it.prelude, before);
                pending.* = !runs and (first or before == true);
                if (runs) return self.nested(frame, nodes);
            },
        }
        return null;
    }

    /// Whether an `@if`, or an `@else` after one, runs.
    fn condition(self: *Evaluator, frame: *const Frame, name: []const u8, prelude: []const u8, pending: ?bool) Error!bool {
        if (std.mem.eql(u8, name, "if")) return (try self.value(frame, prelude)).truthy();
        const runs = pending orelse return error.Syntax;
        if (!runs or prelude.len == 0) return runs;
        const first, const rest = texts.word(prelude);
        if (!std.mem.eql(u8, first, "if")) return error.Syntax;
        return (try self.value(frame, rest)).truthy();
    }

    /// `nodes` in a scope of their own that reaches the globals.
    fn nested(self: *Evaluator, frame: *const Frame, nodes: []const Node) Error!?Value {
        var inner = frame.*;
        inner.scope = try self.scopeIn(frame.scope, true);
        return self.block(&inner, nodes);
    }

    fn scopeIn(self: *Evaluator, parent: *Scope, flow: bool) Error!*Scope {
        const scope = try self.a.create(Scope);
        scope.* = .{ .parent = parent, .flow = flow };
        return scope;
    }

    // Values.

    pub fn value(self: *Evaluator, frame: *const Frame, text: []const u8) Error!Value {
        const Expression = @import("lang/scss_expression.zig").Expression;
        var expression: Expression = .{ .text = text, .host = self, .frame = frame };
        return expression.whole();
    }

    /// `-` and `_` are the same in the names of Sass.
    fn canonical(self: *Evaluator, name: []const u8) Error![]const u8 {
        const result = try self.a.dupe(u8, name);
        std.mem.replaceScalar(u8, result, '_', '-');
        return result;
    }

    pub fn variable(self: *Evaluator, module: *Module, from: *Scope, name: []const u8) Error!Value {
        const wanted = try self.canonical(name);
        var scope: ?*Scope = from;
        while (scope) |each| : (scope = each.parent) {
            if (each.names.get(wanted)) |found| return found;
        }
        for (module.merged.items) |other| {
            if (other.global.names.get(wanted)) |found| return found;
        }
        return error.UnknownVariable;
    }

    fn assign(self: *Evaluator, frame: *const Frame, it: @FieldType(@FieldType(Node, "kind"), "variable")) Error!void {
        const name = try self.canonical(it.name);
        const scope = if (it.global) &frame.module.global else holder(frame.scope, name);
        if (it.global and !scope.names.contains(name)) return error.UnknownVariable;
        if (it.default) {
            if (scope.names.get(name)) |kept| if (kept != .none) return;
        }
        try scope.names.put(self.a, name, try self.value(frame, it.value));
    }

    /// `text` with what `what` says replaced by its value, quoted texts without their quotes.
    pub fn filled(self: *Evaluator, frame: *const Frame, text: []const u8, what: Filling) Error![]const u8 {
        if (std.mem.indexOfAny(u8, text, "#$") == null) return text;
        var result: std.ArrayList(u8) = .empty;
        var at: usize = 0;
        var quote: u8 = 0;
        while (at < text.len) {
            const char = text[at];
            const next = if (at + 1 < text.len) text[at + 1] else 0;
            var expression = text[at..at];
            if (char == '#' and next == '{') {
                const close = try texts.closing(text, at + 1);
                expression = text[at + 2 .. close];
                at = close + 1;
            } else if (what == .all and quote == 0 and char == '$') {
                const name, _ = texts.word(text[at + 1 ..]);
                expression = text[at .. at + 1 + name.len];
                at += expression.len;
            } else {
                if (texts.isQuote(char)) quote = if (quote == 0) char else if (quote == char) 0 else quote;
                try result.append(self.a, char);
                at += 1;
                continue;
            }
            try result.appendSlice(self.a, try values.write(self.a, try self.value(frame, expression), false));
        }
        return result.items;
    }

    // Functions and mixins.

    pub fn callFunction(self: *Evaluator, frame: *const Frame, called: Callable, given: []const u8) Error!Value {
        const from = self.position.*;
        const scope = try self.bound(frame, called, given);
        const result = try self.block(&.{ .module = called.module, .scope = scope }, called.body) orelse return error.Syntax;
        self.position.* = from;
        return result;
    }

    /// A scope with the parameters of `called` set from the arguments, by place or by name, or from their defaults.
    fn bound(self: *Evaluator, frame: *const Frame, called: Callable, given: []const u8) Error!*Scope {
        const scope = try self.scopeIn(&called.module.global, false);
        const parameters = try texts.split(self.a, called.parameters);
        var placed: usize = 0;
        for (try texts.split(self.a, given)) |text| {
            const colon = if (text.len > 0 and text[0] == '$') try texts.find(text, 0, ":") else null;
            const index = if (colon) |at| try placeOf(parameters, texts.trimmed(text[1..at])) else placed;
            if (colon == null) placed += 1;
            if (index >= parameters.len) return error.WrongArguments;
            const kept = try self.canonical((try parameter(parameters[index]))[0]);
            if (scope.names.contains(kept)) return error.WrongArguments;
            try scope.names.put(self.a, kept, try self.value(frame, if (colon) |at| text[at + 1 ..] else text));
        }
        for (parameters) |each| {
            const name, const default = try parameter(each);
            const kept = try self.canonical(name);
            if (scope.names.contains(kept)) continue;
            const text = default orelse return error.WrongArguments;
            try scope.names.put(self.a, kept, try self.value(&.{ .module = called.module, .scope = scope }, text));
        }
        return scope;
    }

    fn include(self: *Evaluator, frame: *const Frame, prelude: []const u8, body: ?[]const Node) Error!void {
        const open = std.mem.indexOfScalar(u8, prelude, '(') orelse prelude.len;
        const close = if (open < prelude.len) try texts.closing(prelude, open) else open;
        // `using ($…)`: arguments for the block.
        if (close + 1 < prelude.len) return error.Unsupported;
        const whole = texts.trimmed(prelude[0..open]);
        const dot = std.mem.indexOfScalar(u8, whole, '.');
        const module = if (dot) |at| switch (frame.module.spaces.get(whole[0..at]) orelse return error.UnknownModule) {
            .file => |found| found,
            .sass => return error.UnknownMixin,
        } else frame.module;
        const called = named(module, .mixins, if (dot) |at| whole[at + 1 ..] else whole) orelse return error.UnknownMixin;
        const scope = try self.bound(frame, called, if (open < close) prelude[open + 1 .. close] else "");
        const content: ?Content = if (body) |nodes| .{ .body = nodes, .frame = frame } else null;
        var inner = frame.*;
        inner.module = called.module;
        inner.scope = scope;
        inner.content = if (content) |*it| it else null;
        if (try self.block(&inner, called.body) != null) return error.Syntax;
    }

    /// The block of the `@include`, with the variables of where it is and the selectors of where the mixin puts it.
    fn contentHere(self: *Evaluator, frame: *const Frame) Error!void {
        const content = frame.content orelse return;
        var inner = frame.*;
        inner.module = content.frame.module;
        inner.scope = try self.scopeIn(content.frame.scope, false);
        inner.content = content.frame.content;
        if (try self.block(&inner, content.body) != null) return error.Syntax;
    }

    // At-rules.

    fn atRule(self: *Evaluator, frame: *const Frame, name: []const u8, prelude: []const u8, body: ?[]const Node) Error!?Value {
        // The at-rules of Sass; one of any other name is of CSS.
        const Kind = enum { mixin, function, include, content, each, @"for", @"return", use };
        const kind = std.meta.stringToEnum(Kind, name) orelse {
            try self.cssRule(frame, name, prelude, body);
            return null;
        };
        switch (kind) {
            .mixin, .function => {
                const nodes = body orelse return error.Syntax;
                const called, const rest = texts.word(prelude);
                if (called.len == 0) return error.Syntax;
                const parameters = if (rest.len > 1 and rest[0] == '(') rest[1..try texts.closing(rest, 0)] else "";
                const into = if (kind == .mixin) &frame.module.mixins else &frame.module.functions;
                try into.put(self.a, called, .{ .parameters = parameters, .body = nodes, .module = frame.module });
            },
            .include => try self.include(frame, prelude, body),
            .content => try self.contentHere(frame),
            .each => return self.eachOf(frame, prelude, body orelse return error.Syntax),
            .@"for" => return self.count(frame, prelude, body orelse return error.Syntax),
            .@"return" => return try self.value(frame, prelude),
            .use => try self.use(frame, prelude),
        }
        return null;
    }

    /// `$a, $b in list`: each item, or its parts when there are more names.
    fn eachOf(self: *Evaluator, frame: *const Frame, prelude: []const u8, body: []const Node) Error!?Value {
        const at = std.mem.indexOf(u8, prelude, " in ") orelse return error.Syntax;
        const names = try texts.split(self.a, prelude[0..at]);
        for (try (try self.value(frame, prelude[at + 4 ..])).items(self.a)) |item| {
            var inner = frame.*;
            inner.scope = try self.scopeIn(frame.scope, true);
            const parts = if (names.len > 1) try item.items(self.a) else &.{item};
            for (names, 0..) |name, index| {
                try inner.scope.names.put(self.a, try self.canonical(try sigil(name)), if (index < parts.len) parts[index] else .none);
            }
            if (try self.block(&inner, body)) |result| return result;
        }
        return null;
    }

    /// `$i from a through b`, or `to b`, which leaves `b` out; down when `b` is the lower.
    fn count(self: *Evaluator, frame: *const Frame, prelude: []const u8, body: []const Node) Error!?Value {
        const from = std.mem.indexOf(u8, prelude, " from ") orelse return error.Syntax;
        const rest = prelude[from + 6 ..];
        const through = std.mem.indexOf(u8, rest, " through ");
        const end = through orelse std.mem.indexOf(u8, rest, " to ") orelse return error.Syntax;
        const name = try self.canonical(try sigil(texts.trimmed(prelude[0..from])));
        const first = try values.numberOf(try self.value(frame, rest[0..end]));
        const last = try values.numberOf(try self.value(frame, rest[end + @as(usize, if (through == null) 4 else 9) ..]));
        const down = last.value < first.value;
        var at = first.value;
        while (if (down) at >= last.value else at <= last.value) : (at += if (down) -1 else 1) {
            if (through == null and at == last.value) break;
            try self.step();
            var inner = frame.*;
            inner.scope = try self.scopeIn(frame.scope, true);
            try inner.scope.names.put(self.a, name, .{ .number = .{ .value = at, .unit = first.unit } });
            if (try self.block(&inner, body)) |result| return result;
        }
        return null;
    }

    /// `"name"`, `"name" as space`, `"name" as *`; a sheet is run, and its CSS written, once.
    fn use(self: *Evaluator, frame: *const Frame, prelude: []const u8) Error!void {
        if (prelude.len == 0 or !texts.isQuote(prelude[0])) return error.Syntax;
        const end = try texts.pastQuoted(prelude, 0);
        const path = prelude[1 .. end - 1];
        const rest = texts.trimmed(prelude[end..]);
        const first, const space = texts.word(rest);
        // `with (…)`.
        if (rest.len > 0 and !std.mem.eql(u8, first, "as")) return error.Unsupported;
        const sass = std.mem.startsWith(u8, path, "sass:");
        const base = if (sass) path[5..] else std.fs.path.stem(path);
        const name = if (rest.len > 0) space else base;
        if (sass) {
            const known = for (@import("lang/scss_functions.zig").modules) |module| {
                if (std.mem.eql(u8, module, base)) break true;
            } else false;
            if (!known) return error.UnknownModule;
            if (std.mem.eql(u8, name, "*")) return error.Unsupported;
            return frame.module.spaces.put(self.a, name, .{ .sass = base });
        }
        const module = try self.sheet(frame.module.file, path);
        if (std.mem.eql(u8, name, "*")) return frame.module.merged.append(self.a, module);
        try frame.module.spaces.put(self.a, name, .{ .file = module });
    }

    /// The sheet `path` seen from the file `from`: `path.scss`, `_path.scss`, or the same with `.sass`.
    fn sheet(self: *Evaluator, from: []const u8, path: []const u8) Error!*Module {
        const whole = try std.fs.path.resolveAllocPosix(self.a, &.{ std.fs.path.dirnamePosix(from) orelse "", path });
        const folder = whole[0 .. whole.len - std.fs.path.basenamePosix(whole).len];
        for ([_][2][]const u8{ .{ "", ".scss" }, .{ "_", ".scss" }, .{ "", ".sass" }, .{ "_", ".sass" } }) |around| {
            const name = try std.mem.concat(self.a, u8, &.{ folder, around[0], whole[folder.len..], around[1] });
            if (self.modules.get(name)) |found| return if (found.loading) error.CircularUse else found;
            const text = self.source.read(self.a, name) catch |err| return if (err == error.OutOfMemory) error.OutOfMemory else error.ReadFailed;
            if (text) |found| return self.load(name, found);
        }
        return error.FileNotFound;
    }

    // The CSS.

    fn rule(self: *Evaluator, frame: *const Frame, selector: []const u8, body: []const Node) Error!void {
        const text = try self.filled(frame, selector, .interpolations);
        if (text[0] == '%') return error.Unsupported;
        var found: std.ArrayList([]const u8) = .empty;
        for (try texts.split(self.a, text)) |child| {
            if (frame.selectors.len == 0) {
                if (std.mem.indexOfScalar(u8, child, '&') != null) return error.OutsideRule;
                try found.append(self.a, child);
            }
            for (frame.selectors) |parent| {
                const placed = if (std.mem.indexOfScalar(u8, child, '&') == null)
                    try std.mem.concat(self.a, u8, &.{ parent, " ", child })
                else
                    try std.mem.replaceOwned(u8, self.a, child, "&", parent);
                try found.append(self.a, placed);
            }
        }
        var inner = frame.*;
        inner.scope = try self.scopeIn(frame.scope, false);
        inner.selectors = found.items;
        inner.rule = self.newBlock();
        if (try self.block(&inner, body) != null) return error.Syntax;
    }

    fn newBlock(self: *Evaluator) usize {
        self.blocks += 1;
        return self.blocks;
    }

    /// A media query, with the value of each `(feature: value)` evaluated.
    fn query(self: *Evaluator, frame: *const Frame, text: []const u8) Error![]const u8 {
        var result: std.ArrayList(u8) = .empty;
        var from: usize = 0;
        while (std.mem.indexOfScalarPos(u8, text, from, '(')) |open| {
            const close = try texts.closing(text, open);
            const inside = text[open + 1 .. close];
            try result.appendSlice(self.a, try self.filled(frame, text[from .. open + 1], .all));
            if (try texts.find(inside, 0, ":")) |colon| {
                const said = try values.write(self.a, try self.value(frame, inside[colon + 1 ..]), true);
                try result.appendSlice(self.a, try self.filled(frame, inside[0 .. colon + 1], .all));
                try result.append(self.a, ' ');
                try result.appendSlice(self.a, said);
            } else try result.appendSlice(self.a, try self.query(frame, inside));
            from = close;
        }
        try result.appendSlice(self.a, try self.filled(frame, text[from..], .all));
        return result.items;
    }

    /// An at-rule of CSS. A conditional one keeps the rule around it, now inside; the others (`@keyframes`,
    /// `@font-face`) begin anew.
    fn cssRule(self: *Evaluator, frame: *const Frame, name: []const u8, prelude: []const u8, body: ?[]const Node) Error!void {
        for (refused) |each_name| {
            if (std.mem.eql(u8, name, each_name)) return error.Unsupported;
        }
        const said = if (std.mem.eql(u8, name, "media")) try self.query(frame, prelude) else try self.filled(frame, prelude, .all);
        const text = try std.mem.concat(self.a, u8, &.{ "@", name, if (said.len > 0) " " else "", said });
        const nodes = body orelse {
            // A sheet of Sass by its old name; those of CSS stay.
            const plain = for ([_][]const u8{ "url(", ".css", "//" }) |mark| {
                if (std.mem.indexOf(u8, said, mark) != null) break true;
            } else false;
            if (std.mem.eql(u8, name, "import") and !plain) return error.Unsupported;
            try self.moveTo(frame.path);
            return self.line(text, ";\n");
        };
        var inner = frame.*;
        const path = try self.a.alloc(Element, frame.path.len + 1);
        @memcpy(path[0..frame.path.len], frame.path);
        path[frame.path.len] = .{ .text = text, .id = self.newBlock() };
        inner.path = path;
        inner.scope = try self.scopeIn(frame.scope, false);
        const keeps = for (conditional) |each_name| {
            if (std.mem.eql(u8, name, each_name)) break true;
        } else false;
        if (!keeps) inner.selectors = &.{};
        if (try self.block(&inner, nodes) != null) return error.Syntax;
    }

    fn declare(self: *Evaluator, frame: *const Frame, name: []const u8, text: []const u8) Error!void {
        // A name made of nothing, `: value`.
        if (name.len == 0) return error.Syntax;
        const property = try self.filled(frame, name, .interpolations);
        // The value of a custom property is any text; the ranges of `unicode-range` are not sums.
        const verbatim = std.mem.startsWith(u8, property, "--") or std.mem.eql(u8, property, "unicode-range");
        const said = if (verbatim) try self.filled(frame, text, .interpolations) else said: {
            break :said try values.write(self.a, try self.value(frame, text), true);
        };
        if (frame.selectors.len == 0 and frame.path.len == 0) return error.OutsideRule;
        if (said.len == 0) return;
        var path: std.ArrayList(Element) = .empty;
        try path.appendSlice(self.a, frame.path);
        if (frame.selectors.len > 0) {
            try path.append(self.a, .{ .text = try std.mem.join(self.a, ", ", frame.selectors), .id = frame.rule });
        }
        try self.moveTo(path.items);
        try self.line(try std.mem.concat(self.a, u8, &.{ property, ": ", said }), ";\n");
    }

    /// Closes and opens blocks until the ones open are those of `path`.
    fn moveTo(self: *Evaluator, path: []const Element) Error!void {
        var same: usize = 0;
        while (same < path.len and same < self.open.items.len and path[same].id == self.open.items[same].id) same += 1;
        try self.closeTo(same);
        for (path[same..]) |element| {
            try self.line(element.text, " {\n");
            try self.open.append(self.a, element);
        }
    }

    fn closeTo(self: *Evaluator, kept: usize) Error!void {
        while (self.open.items.len > kept) {
            _ = self.open.pop();
            try self.line("}", "\n");
        }
    }

    fn line(self: *Evaluator, text: []const u8, end: []const u8) Error!void {
        try self.out.appendNTimes(self.a, ' ', 4 * self.open.items.len);
        try self.out.appendSlice(self.a, text);
        try self.out.appendSlice(self.a, end);
    }
};

/// The scope an assignment to `name` changes: the nearest that has it, the globals only from a flow block; else `from`.
fn holder(from: *Scope, name: []const u8) *Scope {
    var scope = from;
    var flow = true;
    while (true) {
        const parent = scope.parent;
        if (scope.names.contains(name) and (parent != null or flow)) return scope;
        flow = flow and scope.flow;
        scope = parent orelse return from;
    }
}

/// A mixin or function of `module` or of those it merged.
pub fn named(module: *Module, comptime kind: enum { mixins, functions }, name: []const u8) ?Callable {
    if (@field(module, @tagName(kind)).get(name)) |found| return found;
    for (module.merged.items) |other| {
        if (@field(other, @tagName(kind)).get(name)) |found| return found;
    }
    return null;
}

/// Where the parameter `name` is; past the last when there is none.
fn placeOf(parameters: []const []const u8, name: []const u8) Error!usize {
    for (parameters, 0..) |each, index| {
        if (std.mem.eql(u8, (try parameter(each))[0], name)) return index;
    }
    return parameters.len;
}

/// `$name` or `$name: default`.
fn parameter(text: []const u8) Error!struct { []const u8, ?[]const u8 } {
    const colon = try texts.find(text, 0, ":") orelse text.len;
    // `$rest...`.
    if (std.mem.endsWith(u8, text, "...")) return error.Unsupported;
    return .{ try sigil(texts.trimmed(text[0..colon])), if (colon < text.len) text[colon + 1 ..] else null };
}

/// The name after the `$`.
fn sigil(text: []const u8) Error![]const u8 {
    return if (text.len > 1 and text[0] == '$') text[1..] else error.Syntax;
}
