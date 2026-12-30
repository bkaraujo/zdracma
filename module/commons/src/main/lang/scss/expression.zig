//! The value an expression of SCSS has (Interpreter): each level of the grammar is a function, which reads its part of
//! the text and answers its value.
//!
//! As in Sass: `/` separates (`14px/17px`), dividing is `math.div`; `-` and `+` with a space before and none after
//! are a sign. Unlike it: `and`, `or` and `if()` evaluate both sides; what is in `calc()`, `min()`, `max()`,
//! `clamp()`, `env()` and `[…]` goes to the CSS as it is, with its variables replaced.
const std = @import("std");

const functions = @import("lang/scss/functions.zig");
const texts = @import("lang/scss/text.zig");
const types = @import("lang/scss/types.zig");
const Error = types.Error;
const Expression = types.Expression;
const Value = types.Value;
const values = @import("lang/scss/value.zig");

/// The functions of CSS whose arguments are left as they are.
const raw_functions = [_][]const u8{ "calc", "min", "max", "clamp", "env", "url" };

/// All of the text.
pub fn whole(self: *Expression) Error!Value {
    try self.host.enter();
    defer self.host.leave();
    const value = try commas(self);
    _ = skip(self);
    return if (self.at < self.text.len) error.Syntax else value;
}

/// The next character, zero at the end.
fn peek(self: *const Expression, ahead: usize) u8 {
    return if (self.at + ahead < self.text.len) self.text[self.at + ahead] else 0;
}

/// Whether there were spaces.
fn skip(self: *Expression) bool {
    const from = self.at;
    while (std.ascii.isWhitespace(peek(self, 0))) self.at += 1;
    return self.at > from;
}

fn eat(self: *Expression, token: []const u8) bool {
    const from = self.at;
    _ = skip(self);
    const inside = std.ascii.isAlphabetic(token[0]) and texts.isName(peek(self, token.len));
    const found = std.mem.startsWith(u8, self.text[self.at..], token) and !inside;
    // The spaces before what comes next tell a sign from an operator.
    self.at = if (found) self.at + token.len else from;
    return found;
}

/// `a, b, c`; the last comma may have nothing after it.
fn commas(self: *Expression) Error!Value {
    const first = try spaces(self);
    if (!eat(self, ",")) return first;
    var items: std.ArrayList(Value) = .empty;
    try items.append(self.host.a, first);
    while (starts(self)) {
        try items.append(self.host.a, try spaces(self));
        if (!eat(self, ",")) break;
    }
    return .{ .list = .{ .items = items.items, .comma = true } };
}

/// Whether another value begins here.
fn starts(self: *Expression) bool {
    _ = skip(self);
    return self.at < self.text.len and std.mem.indexOfScalar(u8, ",)]}:;=<>*%/", peek(self, 0)) == null;
}

/// `a b c`
fn spaces(self: *Expression) Error!Value {
    const first = try either(self);
    if (!starts(self)) return first;
    var items: std.ArrayList(Value) = .empty;
    try items.append(self.host.a, first);
    while (starts(self)) try items.append(self.host.a, try either(self));
    return .{ .list = .{ .items = items.items, .comma = false } };
}

fn either(self: *Expression) Error!Value {
    var left = try both(self);
    while (eat(self, "or")) {
        const right = try both(self);
        if (!left.truthy()) left = right;
    }
    return left;
}

fn both(self: *Expression) Error!Value {
    var left = try equality(self);
    while (eat(self, "and")) {
        const right = try equality(self);
        if (left.truthy()) left = right;
    }
    return left;
}

fn equality(self: *Expression) Error!Value {
    var left = try relation(self);
    while (true) {
        const wanted = if (eat(self, "==")) true else if (eat(self, "!=")) false else return left;
        const same = values.equal(left, try relation(self));
        left = .{ .boolean = same == wanted };
    }
}

fn relation(self: *Expression) Error!Value {
    const left = try sum(self);
    // The longer ones first.
    const operators = [_]struct { []const u8, std.math.CompareOperator }{ .{ "<=", .lte }, .{ ">=", .gte }, .{ "<", .lt }, .{ ">", .gt } };
    for (operators) |operator| {
        if (eat(self, operator[0])) return .{ .boolean = (try values.compare(left, try sum(self))).compare(operator[1]) };
    }
    return left;
}

fn sum(self: *Expression) Error!Value {
    var left = try product(self);
    while (true) {
        const from = self.at;
        const apart = skip(self);
        const operator = peek(self, 0);
        const sign = apart and !std.ascii.isWhitespace(peek(self, 1));
        if ((operator != '+' and operator != '-') or sign) {
            self.at = from;
            return left;
        }
        self.at += 1;
        const right = try product(self);
        const result = if (operator == '+') try values.add(self.host.a, left, right) else try values.subtract(left, right);
        left = result;
    }
}

fn product(self: *Expression) Error!Value {
    var left = try unary(self);
    while (true) {
        const result: Value = if (eat(self, "*"))
            try values.multiply(left, try unary(self))
        else if (eat(self, "%"))
            try values.modulo(left, try unary(self))
        else if (eat(self, "/")) divided: {
            const right = try unary(self);
            break :divided .plain(try std.mem.concat(self.host.a, u8, &.{ try css(self, left), " / ", try css(self, right) }));
        } else return left;
        left = result;
    }
}

fn css(self: *Expression, value: Value) Error![]const u8 {
    return values.write(self.host.a, value, true);
}

fn unary(self: *Expression) Error!Value {
    if (eat(self, "not")) return .{ .boolean = !(try unary(self)).truthy() };
    _ = skip(self);
    const next = peek(self, 1);
    // The sign of a number and the dash of a name are read with them.
    if (peek(self, 0) != '-' or std.ascii.isDigit(next) or next == '.' or next == '#' or texts.isName(next)) return primary(self);
    self.at += 1;
    return values.multiply(.{ .number = .{ .value = -1 } }, try unary(self));
}

fn primary(self: *Expression) Error!Value {
    const char = peek(self, 0);
    switch (char) {
        '(' => return parenthesis(self),
        '"', '\'' => {
            const end = try texts.pastQuoted(self.text, self.at);
            const bytes = try self.host.filled(self.frame, self.text[self.at + 1 .. end - 1], .interpolations);
            self.at = end;
            return .{ .text = .{ .bytes = bytes, .quote = char } };
        },
        '$' => {
            self.at += 1;
            return self.host.variable(self.frame.module, self.frame.scope, try name(self));
        },
        '[' => return .plain(try raw(self, .all)),
        '!' => {
            self.at += 1;
            return .plain(try std.mem.concat(self.host.a, u8, &.{ "!", try name(self) }));
        },
        '#' => if (peek(self, 1) != '{') {
            const from = self.at;
            self.at += 1;
            _ = try name(self);
            const text = self.text[from..self.at];
            return if (values.hex(text)) |color| .{ .color = color } else .plain(text);
        },
        '0'...'9', '.', '+' => return number(self),
        '-' => if (std.ascii.isDigit(peek(self, 1)) or peek(self, 1) == '.') return number(self),
        else => {},
    }
    return word(self);
}

/// `(…)`: a value, an empty list or a map.
fn parenthesis(self: *Expression) Error!Value {
    const close = try texts.closing(self.text, self.at);
    const inner = texts.trimmed(self.text[self.at + 1 .. close]);
    self.at = close + 1;
    if (inner.len == 0) return .{ .list = .{ .items = &.{}, .comma = false } };
    if (try texts.find(inner, 0, ":") == null) return of(self, inner);
    var entries: std.ArrayList(types.Entry) = .empty;
    for (try texts.split(self.host.a, inner)) |part| {
        const colon = try texts.find(part, 0, ":") orelse return error.Syntax;
        try entries.append(self.host.a, .{ .key = try of(self, part[0..colon]), .value = try of(self, part[colon + 1 ..]) });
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
    digits(self);
    if (peek(self, 0) == '.' and std.ascii.isDigit(peek(self, 1))) {
        self.at += 1;
        digits(self);
    }
    const signed: usize = @intFromBool(peek(self, 1) == '-' or peek(self, 1) == '+');
    if (std.ascii.toLower(peek(self, 0)) == 'e' and std.ascii.isDigit(peek(self, 1 + signed))) {
        self.at += 1 + signed;
        digits(self);
    }
    const amount = std.fmt.parseFloat(f64, self.text[from..self.at]) catch return error.Syntax;
    const start = self.at;
    if (peek(self, 0) == '%') self.at += 1 else while (std.ascii.isAlphabetic(peek(self, 0))) self.at += 1;
    return .{ .number = .{ .value = amount, .unit = self.text[start..self.at] } };
}

fn digits(self: *Expression) void {
    while (std.ascii.isDigit(peek(self, 0))) self.at += 1;
}

/// A name, with its interpolations replaced.
fn name(self: *Expression) Error![]const u8 {
    const from = self.at;
    while (true) {
        if (texts.isName(peek(self, 0))) {
            self.at += 1;
        } else if (peek(self, 0) == '#' and peek(self, 1) == '{') {
            self.at = try texts.closing(self.text, self.at + 1) + 1;
        } else break;
    }
    if (self.at == from) return error.Syntax;
    return self.host.filled(self.frame, self.text[from..self.at], .interpolations);
}

/// A keyword, a function or what a module has.
fn word(self: *Expression) Error!Value {
    const found = try name(self);
    if (peek(self, 0) == '.') {
        self.at += 1;
        return member(self, found);
    }
    if (peek(self, 0) == '(') return function(self, found);
    if (std.mem.eql(u8, found, "true")) return .{ .boolean = true };
    if (std.mem.eql(u8, found, "false")) return .{ .boolean = false };
    return if (std.mem.eql(u8, found, "null")) .none else .plain(found);
}

/// `space.$variable` or `space.function(…)`.
fn member(self: *Expression, space: []const u8) Error!Value {
    const owner = self.frame.module.spaces.get(space) orelse return error.UnknownModule;
    if (peek(self, 0) == '$') {
        self.at += 1;
        const wanted = try name(self);
        return switch (owner) {
            .file => |module| self.host.variable(module, &module.global, wanted),
            .sass => error.UnknownVariable,
        };
    }
    const wanted = try name(self);
    if (peek(self, 0) != '(') return error.Syntax;
    const given = try arguments(self);
    switch (owner) {
        .file => |module| {
            const found = module.functions.get(wanted) orelse return error.UnknownFunction;
            return self.host.callFunction(self.frame, found, given);
        },
        .sass => |prefix| {
            const whole_name = try std.fmt.allocPrint(self.host.a, "{s}.{s}", .{ prefix, wanted });
            return try functions.call(self.host.a, whole_name, try positional(self, given)) orelse error.UnknownFunction;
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
        const inside = try raw(self, if (std.mem.eql(u8, called, "url")) .interpolations else .all);
        return .plain(try std.mem.concat(self.host.a, u8, &.{ called, inside }));
    }
    const inside = try arguments(self);
    const evaluators = @import("lang/scss/evaluator.zig");
    if (evaluators.named(self.frame.module, .functions, called)) |found| return self.host.callFunction(self.frame, found, inside);
    const given = try positional(self, inside);
    if (try functions.call(self.host.a, called, given)) |result| return result;
    const listed = try css(self, .{ .list = .{ .items = given, .comma = true } });
    return .plain(try std.fmt.allocPrint(self.host.a, "{s}({s})", .{ called, listed }));
}

fn positional(self: *Expression, inside: []const u8) Error![]const Value {
    const parts = try texts.split(self.host.a, inside);
    const given = try self.host.a.alloc(Value, parts.len);
    for (parts, given) |part, *one| one.* = try of(self, part);
    return given;
}

/// What is between the brackets that open here, brackets included.
fn raw(self: *Expression, what: types.Filling) Error![]const u8 {
    const close = try texts.closing(self.text, self.at);
    defer self.at = close + 1;
    return self.host.filled(self.frame, self.text[self.at .. close + 1], what);
}
