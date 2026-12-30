//! The state of the text, and showing a string: a glyph for each code.
const std = @import("std");
const Allocator = std.mem.Allocator;

const content = @import("pdf/content.zig");
const fonts = @import("pdf/font.zig");
const matrices = @import("pdf/matrix.zig");
const Matrix = matrices.Matrix;

/// Where it starts and ends on the page, with `y` growing upwards, and the width of a space there.
pub const Glyph = struct { x: f64, y: f64, end: f64, space: f64, height: f64, text: []const u8 };

/// What the operators set. `ctm` takes to the page; `text` is where the next glyph goes and `line` where its line
/// starts; `scale` is the horizontal one, 1 for 100%.
pub const State = struct {
    ctm: Matrix = .{},
    text: Matrix = .{},
    line: Matrix = .{},
    font: ?*const fonts.Font = null,
    size: f64 = 0,
    leading: f64 = 0,
    char_spacing: f64 = 0,
    word_spacing: f64 = 0,
    scale: f64 = 1,
    rise: f64 = 0,

    pub fn begin(self: *State) void {
        self.text = .{};
        self.line = .{};
    }

    fn moveLine(self: *State, x: f64, y: f64) void {
        self.line = Matrix.translation(x, y).times(self.line);
        self.text = self.line;
    }

    pub fn newLine(self: *State) void {
        self.moveLine(0, -self.leading);
    }

    /// Along the line, in the units of the text.
    pub fn advance(self: *State, distance: f64) void {
        self.text = Matrix.translation(distance * self.scale, 0).times(self.text);
    }

    /// The operators that only change the state; `numbers` end with their operands.
    pub fn set(self: *State, operator: content.Operator, numbers: [6]f64) void {
        const x = numbers[4];
        const y = numbers[5];
        switch (operator) {
            .Td => self.moveLine(x, y),
            .TD => {
                self.leading = -y;
                self.moveLine(x, y);
            },
            .Tm => {
                self.line = .{ .values = numbers };
                self.text = self.line;
            },
            .@"T*" => self.newLine(),
            .TL => self.leading = y,
            .Tc => self.char_spacing = y,
            .Tw => self.word_spacing = y,
            .Tz => self.scale = y / 100,
            // `Ts`, the only other one that only changes the state.
            else => self.rise = y,
        }
    }
};

pub fn string(a: Allocator, state: *State, out: *std.ArrayList(Glyph), bytes: []const u8) (error{Unreadable} || Allocator.Error)!void {
    const font = state.font orelse return error.Unreadable;
    const size = font.size();
    var at: usize = 0;
    while (at + size <= bytes.len) : (at += size) {
        var code: u32 = 0;
        for (bytes[at..][0..size]) |byte| code = code * 256 + byte;
        const width = font.width(code) * state.size;
        const glyph = placed(state, width, font.space() * state.size, try font.text(a, code));
        // A place that is not a number breaks the order the lines are sorted by.
        for ([_]f64{ glyph.x, glyph.y, glyph.end, glyph.space, glyph.height }) |value| {
            if (!std.math.isFinite(value)) return error.Unreadable;
        }
        try out.append(a, glyph);
        const extra: f64 = if (size == 1 and code == 32) state.word_spacing else 0;
        state.advance(width + state.char_spacing + extra);
    }
}

fn placed(state: *const State, width: f64, space: f64, text: []const u8) Glyph {
    const to_page = Matrix.translation(0, state.rise).times(state.text).times(state.ctm);
    const horizontal = @abs(to_page.values[0]);
    return .{
        .x = to_page.values[4],
        .y = to_page.values[5],
        .end = to_page.values[4] + width * state.scale * horizontal,
        .space = space * state.scale * horizontal,
        .height = state.size * @abs(to_page.values[3]),
        .text = text,
    };
}
