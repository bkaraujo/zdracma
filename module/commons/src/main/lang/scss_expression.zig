//! The value an expression of SCSS has (Interpreter): each level of the grammar is a function, which reads its part of
//! the text and answers its value.
//!
//! As in Sass: `/` separates (`14px/17px`), dividing is `math.div`; `-` and `+` with a space before and none after
//! are a sign. Unlike it: `and`, `or` and `if()` evaluate both sides; what is in `calc()`, `min()`, `max()`,
//! `clamp()`, `env()` and `[…]` goes to the CSS as it is, with its variables replaced.
const std = @import("std");

const evaluators = @import("lang/scss_evaluator.zig");
const functions = @import("lang/scss_functions.zig");
const texts = @import("lang/scss_text.zig");
const Error = texts.Error;
const values = @import("lang/scss_value.zig");
const Value = values.Value;

/// The functions of CSS whose arguments are left as they are.
const raw_functions = [_][]const u8{ "calc", "min", "max", "clamp", "env", "url" };

/// Reads one expression, `text`, from `at` on. The variables and functions come from `frame`; `host` runs the calls and
/// limits how deep they go.
pub const Expression = struct {
    text: []const u8,
    host: *evaluators.Evaluator,
    frame: *const evaluators.Frame,
    at: usize = 0,

    /// All of the text.
    pub fn whole(self: *Expression) Error!Value {
        try self.host.enter();
        defer self.host.leave();
        const value = try self.commas();
        _ = self.skip();
        return if (self.at < self.text.len) error.Syntax else value;
    }

    /// The next character, zero at the end.
    fn peek(self: *const Expression, ahead: usize) u8 {
        return if (self.at + ahead < self.text.len) self.text[self.at + ahead] else 0;
    }

    /// Whether there were spaces.
    fn skip(self: *Expression) bool {
        const from = self.at;
        while (std.ascii.isWhitespace(self.peek(0))) self.at += 1;
        return self.at > from;
    }

    fn eat(self: *Expression, token: []const u8) bool {
        const from = self.at;
        _ = self.skip();
        const inside = std.ascii.isAlphabetic(token[0]) and texts.isName(self.peek(token.len));
        const found = std.mem.startsWith(u8, self.text[self.at..], token) and !inside;
        // The spaces before what comes next tell a sign from an operator.
        self.at = if (found) self.at + token.len else from;
        return found;
    }

    /// `a, b, c`; the last comma may have nothing after it.
    fn commas(self: *Expression) Error!Value {
        const first = try self.spaces();
        if (!self.eat(",")) return first;
        var items: std.ArrayList(Value) = .empty;
        try items.append(self.host.a, first);
        while (self.starts()) {
            try items.append(self.host.a, try self.spaces());
            if (!self.eat(",")) break;
        }
        return .{ .list = .{ .items = items.items, .comma = true } };
    }

    /// Whether another value begins here.
    fn starts(self: *Expression) bool {
        _ = self.skip();
        return self.at < self.text.len and std.mem.indexOfScalar(u8, ",)]}:;=<>*%/", self.peek(0)) == null;
    }

    /// `a b c`
    fn spaces(self: *Expression) Error!Value {
        const first = try self.either();
        if (!self.starts()) return first;
        var items: std.ArrayList(Value) = .empty;
        try items.append(self.host.a, first);
        while (self.starts()) try items.append(self.host.a, try self.either());
        return .{ .list = .{ .items = items.items, .comma = false } };
    }

    fn either(self: *Expression) Error!Value {
        var left = try self.both();
        while (self.eat("or")) {
            const right = try self.both();
            if (!left.truthy()) left = right;
        }
        return left;
    }

    fn both(self: *Expression) Error!Value {
        var left = try self.equality();
        while (self.eat("and")) {
            const right = try self.equality();
            if (left.truthy()) left = right;
        }
        return left;
    }

    fn equality(self: *Expression) Error!Value {
        var left = try self.relation();
        while (true) {
            const wanted = if (self.eat("==")) true else if (self.eat("!=")) false else return left;
            const same = values.equal(left, try self.relation());
            left = .{ .boolean = same == wanted };
        }
    }

    fn relation(self: *Expression) Error!Value {
        const left = try self.sum();
        // The longer ones first.
        const operators = [_]struct { []const u8, std.math.CompareOperator }{ .{ "<=", .lte }, .{ ">=", .gte }, .{ "<", .lt }, .{ ">", .gt } };
        for (operators) |operator| {
            if (self.eat(operator[0])) return .{ .boolean = (try values.compare(left, try self.sum())).compare(operator[1]) };
        }
        return left;
    }

    fn sum(self: *Expression) Error!Value {
        var left = try self.product();
        while (true) {
            const from = self.at;
            const apart = self.skip();
            const operator = self.peek(0);
            const sign = apart and !std.ascii.isWhitespace(self.peek(1));
            if ((operator != '+' and operator != '-') or sign) {
                self.at = from;
                return left;
            }
            self.at += 1;
            const right = try self.product();
            const result = if (operator == '+') try values.add(self.host.a, left, right) else try values.subtract(left, right);
            left = result;
        }
    }

    fn product(self: *Expression) Error!Value {
        var left = try self.unary();
        while (true) {
            const result: Value = if (self.eat("*"))
                try values.multiply(left, try self.unary())
            else if (self.eat("%"))
                try values.modulo(left, try self.unary())
            else if (self.eat("/")) divided: {
                const right = try self.unary();
                break :divided .plain(try std.mem.concat(self.host.a, u8, &.{ try self.css(left), " / ", try self.css(right) }));
            } else return left;
            left = result;
        }
    }

    fn css(self: *Expression, value: Value) Error![]const u8 {
        return values.write(self.host.a, value, true);
    }

    fn unary(self: *Expression) Error!Value {
        if (self.eat("not")) return .{ .boolean = !(try self.unary()).truthy() };
        _ = self.skip();
        const next = self.peek(1);
        // The sign of a number and the dash of a name are read with them.
        if (self.peek(0) != '-' or std.ascii.isDigit(next) or next == '.' or next == '#' or texts.isName(next)) return self.primary();
        self.at += 1;
        return values.multiply(.{ .number = .{ .value = -1 } }, try self.unary());
    }

    fn primary(self: *Expression) Error!Value {
        const char = self.peek(0);
        switch (char) {
            '(' => return self.parenthesis(),
            '"', '\'' => {
                const end = try texts.pastQuoted(self.text, self.at);
                const bytes = try self.host.filled(self.frame, self.text[self.at + 1 .. end - 1], .interpolations);
                self.at = end;
                return .{ .text = .{ .bytes = bytes, .quote = char } };
            },
            '$' => {
                self.at += 1;
                return self.host.variable(self.frame.module, self.frame.scope, try self.name());
            },
            '[' => return .plain(try self.raw(.all)),
            '!' => {
                self.at += 1;
                return .plain(try std.mem.concat(self.host.a, u8, &.{ "!", try self.name() }));
            },
            '#' => if (self.peek(1) != '{') {
                const from = self.at;
                self.at += 1;
                _ = try self.name();
                const text = self.text[from..self.at];
                return if (values.hex(text)) |color| .{ .color = color } else .plain(text);
            },
            '0'...'9', '.', '+' => return self.number(),
            '-' => if (std.ascii.isDigit(self.peek(1)) or self.peek(1) == '.') return self.number(),
            else => {},
        }
        return self.word();
    }

    /// `(…)`: a value, an empty list or a map.
    fn parenthesis(self: *Expression) Error!Value {
        const close = try texts.closing(self.text, self.at);
        const inner = texts.trimmed(self.text[self.at + 1 .. close]);
        self.at = close + 1;
        if (inner.len == 0) return .{ .list = .{ .items = &.{}, .comma = false } };
        if (try texts.find(inner, 0, ":") == null) return self.of(inner);
        var entries: std.ArrayList(values.Entry) = .empty;
        for (try texts.split(self.host.a, inner)) |part| {
            const colon = try texts.find(part, 0, ":") orelse return error.Syntax;
            try entries.append(self.host.a, .{ .key = try self.of(part[0..colon]), .value = try self.of(part[colon + 1 ..]) });
        }
        return .{ .map = entries.items };
    }

    /// The value of another text, in the same place.
    fn of(self: *Expression, text: []const u8) Error!Value {
        return self.host.value(self.frame, text);
    }

    fn number(self: *Expression) Error!Value {
        const from = self.at;
        self.at += 1;
        self.digits();
        if (self.peek(0) == '.' and std.ascii.isDigit(self.peek(1))) {
            self.at += 1;
            self.digits();
        }
        const signed: usize = @intFromBool(self.peek(1) == '-' or self.peek(1) == '+');
        if (std.ascii.toLower(self.peek(0)) == 'e' and std.ascii.isDigit(self.peek(1 + signed))) {
            self.at += 1 + signed;
            self.digits();
        }
        const amount = std.fmt.parseFloat(f64, self.text[from..self.at]) catch return error.Syntax;
        const start = self.at;
        if (self.peek(0) == '%') self.at += 1 else while (std.ascii.isAlphabetic(self.peek(0))) self.at += 1;
        return .{ .number = .{ .value = amount, .unit = self.text[start..self.at] } };
    }

    fn digits(self: *Expression) void {
        while (std.ascii.isDigit(self.peek(0))) self.at += 1;
    }

    /// A name, with its interpolations replaced.
    fn name(self: *Expression) Error![]const u8 {
        const from = self.at;
        while (true) {
            if (texts.isName(self.peek(0))) {
                self.at += 1;
            } else if (self.peek(0) == '#' and self.peek(1) == '{') {
                self.at = try texts.closing(self.text, self.at + 1) + 1;
            } else break;
        }
        if (self.at == from) return error.Syntax;
        return self.host.filled(self.frame, self.text[from..self.at], .interpolations);
    }

    /// A keyword, a function or what a module has.
    fn word(self: *Expression) Error!Value {
        const found = try self.name();
        if (self.peek(0) == '.') {
            self.at += 1;
            return self.member(found);
        }
        if (self.peek(0) == '(') return self.function(found);
        if (std.mem.eql(u8, found, "true")) return .{ .boolean = true };
        if (std.mem.eql(u8, found, "false")) return .{ .boolean = false };
        return if (std.mem.eql(u8, found, "null")) .none else .plain(found);
    }

    /// `space.$variable` or `space.function(…)`.
    fn member(self: *Expression, space: []const u8) Error!Value {
        const owner = self.frame.module.spaces.get(space) orelse return error.UnknownModule;
        if (self.peek(0) == '$') {
            self.at += 1;
            const wanted = try self.name();
            return switch (owner) {
                .file => |module| self.host.variable(module, &module.global, wanted),
                .sass => error.UnknownVariable,
            };
        }
        const wanted = try self.name();
        if (self.peek(0) != '(') return error.Syntax;
        const given = try self.arguments();
        switch (owner) {
            .file => |module| {
                const found = module.functions.get(wanted) orelse return error.UnknownFunction;
                return self.host.callFunction(self.frame, found, given);
            },
            .sass => |prefix| {
                const whole_name = try std.fmt.allocPrint(self.host.a, "{s}.{s}", .{ prefix, wanted });
                return try functions.call(self.host.a, whole_name, try self.positional(given)) orelse error.UnknownFunction;
            },
        }
    }

    /// The text between the parentheses that open here.
    fn arguments(self: *Expression) Error![]const u8 {
        const close = try texts.closing(self.text, self.at);
        defer self.at = close + 1;
        return self.text[self.at + 1 .. close];
    }

    /// One of the sheet, one of Sass or else one of CSS, written with its arguments evaluated.
    fn function(self: *Expression, called: []const u8) Error!Value {
        for (raw_functions) |kept| {
            if (!std.mem.eql(u8, called, kept)) continue;
            const inside = try self.raw(if (std.mem.eql(u8, called, "url")) .interpolations else .all);
            return .plain(try std.mem.concat(self.host.a, u8, &.{ called, inside }));
        }
        const inside = try self.arguments();
        if (evaluators.named(self.frame.module, .functions, called)) |found| return self.host.callFunction(self.frame, found, inside);
        const given = try self.positional(inside);
        if (try functions.call(self.host.a, called, given)) |result| return result;
        const listed = try self.css(.{ .list = .{ .items = given, .comma = true } });
        return .plain(try std.fmt.allocPrint(self.host.a, "{s}({s})", .{ called, listed }));
    }

    fn positional(self: *Expression, inside: []const u8) Error![]const Value {
        const parts = try texts.split(self.host.a, inside);
        const given = try self.host.a.alloc(Value, parts.len);
        for (parts, given) |part, *one| one.* = try self.of(part);
        return given;
    }

    /// What is between the brackets that open here, brackets included.
    fn raw(self: *Expression, what: evaluators.Filling) Error![]const u8 {
        const close = try texts.closing(self.text, self.at);
        defer self.at = close + 1;
        return self.host.filled(self.frame, self.text[self.at .. close + 1], what);
    }
};
