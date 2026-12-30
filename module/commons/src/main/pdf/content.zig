//! The operators of a content stream that show text, or move it: what comes out is each glyph where it stands.
const std = @import("std");
const Allocator = std.mem.Allocator;

const files = @import("pdf/file.zig");
const Error = files.Error;
const File = files.File;
const fonts = @import("pdf/font.zig");
const matrices = @import("pdf/matrix.zig");
const Matrix = matrices.Matrix;
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;
const Parser = objects.Parser;
const Value = objects.Value;
const show = @import("pdf/show.zig");

/// Forms inside forms deeper than this are a loop.
const forms_max = 8;

/// The operators read, by the names they have in the stream; any other is passed over.
pub const Operator = enum { q, Q, cm, BT, Tf, Td, TD, Tm, @"T*", TL, Tc, Tw, Tz, Ts, Tj, TJ, @"'", @"\"", Do };

/// Runs one content stream, adding its glyphs to `out`. `stack` holds the states `q` saved; `depth` is how many forms
/// it is inside of.
pub const Interpreter = struct {
    file: *File,
    resources: Dict,
    state: show.State = .{},
    stack: std.ArrayList(show.State) = .empty,
    out: *std.ArrayList(show.Glyph),
    depth: u8 = 0,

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
            if (std.meta.stringToEnum(Operator, word)) |operator| try self.apply(operator, operands.items);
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
            .Tf => try self.font(operands, numbers[5]),
            .Td, .TD, .Tm, .@"T*", .TL, .Tc, .Tw, .Tz, .Ts => self.state.set(operator, numbers),
            .Tj, .TJ, .@"'", .@"\"" => try self.text(operator, numbers, last),
            .Do => try self.form(last.asName()),
        }
    }

    fn text(self: *Interpreter, operator: Operator, numbers: [6]f64, last: Value) Error!void {
        if (operator == .@"\"") {
            // `aw ac string "`: the two numbers are before the string.
            self.state.word_spacing = numbers[3];
            self.state.char_spacing = numbers[4];
        }
        if (operator == .@"'" or operator == .@"\"") self.state.newLine();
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
        self.state.font = try self.loaded(listed.get(operands[operands.len - 2].asName()));
        self.state.size = size;
    }

    /// The font, loaded once for the whole document when it is an object of its own.
    fn loaded(self: *Interpreter, wanted: Value) Error!*const fonts.Font {
        const file = self.file;
        if (wanted == .ref) {
            if (file.fonts.get(wanted.ref.number)) |found| return found;
        }
        const font_loaded = try file.a.create(fonts.Font);
        font_loaded.* = try fonts.load(file, (try file.resolve(wanted)).asDict());
        if (wanted == .ref) try file.fonts.put(file.a, wanted.ref.number, font_loaded);
        return font_loaded;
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
};

/// The data of an inline image, which is not of the syntax.
fn skipImage(parser: *Parser) void {
    const end = std.mem.findPos(u8, parser.bytes, parser.pos, "EI") orelse parser.bytes.len;
    parser.pos = @min(end + 2, parser.bytes.len);
}
