//! What the operators do to the state of the text.
const types = @import("pdf/content/types.zig");
const Matrix = types.Matrix;
const State = types.State;

pub fn begin(self: *State) void {
    self.text = .{};
    self.line = .{};
}

fn moveLine(self: *State, x: f64, y: f64) void {
    self.line = Matrix.translation(x, y).times(self.line);
    self.text = self.line;
}

pub fn newLine(self: *State) void {
    moveLine(self, 0, -self.leading);
}

/// Along the line, in the units of the text.
pub fn advance(self: *State, distance: f64) void {
    self.text = Matrix.translation(distance * self.scale, 0).times(self.text);
}

/// The operators that only change the state; `numbers` end with their operands.
pub fn set(self: *State, operator: types.Operator, numbers: [6]f64) void {
    const x = numbers[4];
    const y = numbers[5];
    switch (operator) {
        .Td => moveLine(self, x, y),
        .TD => {
            self.leading = -y;
            moveLine(self, x, y);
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
