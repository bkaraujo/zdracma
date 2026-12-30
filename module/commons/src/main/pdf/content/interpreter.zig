//! The operators of a content stream that show text, or move it: what comes out is each glyph where it stands.
const std = @import("std");

const types = @import("pdf/content/types.zig");
const Interpreter = types.Interpreter;
const Matrix = types.Matrix;
const Operator = types.Operator;
const Error = @import("pdf/encryption/types.zig").Error;
const Font = @import("pdf/font/types.zig").Font;
const objects = @import("pdf/object/types.zig");
const Parser = objects.Parser;
const Value = objects.Value;

/// Forms inside forms deeper than this are a loop.
const forms_max = 8;

pub fn run(self: *Interpreter, data: []const u8) Error!void {
    // A form is read each time it is drawn.
    try self.file.budget.spend(data.len);
    var parser: Parser = .{ .a = self.file.a, .bytes = data };
    var operands: std.ArrayList(Value) = .empty;
    while (!parser.done()) {
        const value = try parser.value();
        const word = switch (value) {
            .word => |word| word,
            else => {
                try operands.append(self.file.a, value);
                continue;
            },
        };
        if (std.mem.eql(u8, word, "BI")) skipImage(&parser);
        if (std.meta.stringToEnum(Operator, word)) |operator| try apply(self, operator, operands.items);
        operands.clearRetainingCapacity();
    }
}

fn apply(self: *Interpreter, operator: Operator, operands: []const Value) Error!void {
    var numbers: [6]f64 = @splat(0);
    const count = @min(operands.len, 6);
    for (numbers[6 - count ..], operands[operands.len - count ..]) |*number, operand| number.* = operand.asNumber();
    const last: Value = if (operands.len > 0) operands[operands.len - 1] else .null;
    switch (operator) {
        .q => try self.stack.append(self.file.a, self.state),
        .Q => self.state = self.stack.pop() orelse self.state,
        .cm => self.state.ctm = (Matrix{ .values = numbers }).times(self.state.ctm),
        .BT => self.state.begin(),
        .Tf => try font(self, operands, numbers[5]),
        .Td, .TD, .Tm, .@"T*", .TL, .Tc, .Tw, .Tz, .Ts => self.state.set(operator, numbers),
        .Tj, .TJ, .@"'", .@"\"" => try text(self, operator, numbers, last),
        .Do => try form(self, last.asName()),
    }
}

fn text(self: *Interpreter, operator: Operator, numbers: [6]f64, last: Value) Error!void {
    if (operator == .@"\"") {
        // `aw ac string "`: the two numbers are before the string.
        self.state.word_spacing = numbers[3];
        self.state.char_spacing = numbers[4];
    }
    if (operator == .@"'" or operator == .@"\"") self.state.newLine();

    const show = @import("pdf/content/show.zig");
    if (operator != .TJ) return show.string(self.file.a, &self.state, self.out, last.asString());
    for (last.asArray()) |item| {
        if (item == .number) {
            self.state.advance(-item.number * 0.001 * self.state.size);
        } else try show.string(self.file.a, &self.state, self.out, item.asString());
    }
}

fn font(self: *Interpreter, operands: []const Value, size: f64) Error!void {
    if (operands.len < 2) return error.Unreadable;
    const listed = (try self.file.get(self.resources, "Font")).asDict();
    try self.file.budget.spend(listed.entries.len);
    self.state.font = try loaded(self, listed.get(operands[operands.len - 2].asName()));
    self.state.size = size;
}

/// The font, loaded once for the whole document when it is an object of its own.
fn loaded(self: *Interpreter, wanted: Value) Error!*const Font {
    const file = self.file;
    if (wanted == .ref) {
        if (file.fonts.get(wanted.ref.number)) |found| return found;
    }

    const fonts = @import("pdf/font/font.zig");
    const result = try file.a.create(Font);
    result.* = try fonts.load(file, (try file.resolve(wanted)).asDict());
    if (wanted == .ref) try file.fonts.put(file.a, wanted.ref.number, result);
    return result;
}

/// A form is a content of its own, inside this one.
fn form(self: *Interpreter, name: []const u8) Error!void {
    const listed = (try self.file.get(self.resources, "XObject")).asDict();
    const found = try self.file.get(listed, name);
    const dict = found.asDict();
    try self.file.budget.spend(dict.entries.len);
    if (!std.mem.eql(u8, dict.get("Subtype").asName(), "Form") or self.depth >= forms_max) return;
    const own = (try self.file.get(dict, "Resources")).asDict();
    var inner: Interpreter = .{ .file = self.file, .resources = own, .state = self.state, .out = self.out, .depth = self.depth + 1 };
    if (own.entries.len == 0) inner.resources = self.resources;
    const matrix = (try self.file.get(dict, "Matrix")).asArray();
    inner.state.ctm = Matrix.of(matrix).times(self.state.ctm);
    try inner.run(try self.file.content(found));
}

/// The data of an inline image, which is not of the syntax.
fn skipImage(parser: *Parser) void {
    const end = std.mem.findPos(u8, parser.bytes, parser.pos, "EI") orelse parser.bytes.len;
    parser.pos = @min(end + 2, parser.bytes.len);
}
