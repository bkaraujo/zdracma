//! The functions of `Parser`, which reads the letters and numbers of the path data.
const std = @import("std");

const types = @import("icons/outline/types.zig");

/// The next letter, or null at the end.
pub fn command(self: *types.Parser) ?u8 {
    skipSeparators(self);
    if (self.index == self.text.len) return null;
    self.index += 1;
    return self.text[self.index - 1];
}

/// The next two numbers, y turned up.
pub fn point(self: *types.Parser) types.OutlineError!types.Vec {
    const x = try number(self);
    const y = try number(self);
    return .{ x, types.units_per_em - y };
}

fn number(self: *types.Parser) types.OutlineError!f32 {
    skipSeparators(self);
    const start = self.index;
    if (self.index < self.text.len and self.text[self.index] == '-') self.index += 1;
    while (self.index < self.text.len and (std.ascii.isDigit(self.text[self.index]) or self.text[self.index] == '.')) {
        self.index += 1;
    }
    return std.fmt.parseFloat(f32, self.text[start..self.index]) catch error.InvalidPath;
}

fn skipSeparators(self: *types.Parser) void {
    while (self.index < self.text.len and (self.text[self.index] == ' ' or self.text[self.index] == ',')) self.index += 1;
}
