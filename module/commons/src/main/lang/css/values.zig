//! Reads the values of CSS: colors and pixels.
const std = @import("std");

const types = @import("lang/css/types.zig");
const Error = types.Error;

/// `#RGB`, `#RRGGBB` or `#RRGGBBAA`.
pub fn color(text: []const u8) Error!types.Rgba {
    if (text.len == 0 or text[0] != '#') return error.InvalidValue;
    const digits = text[1..];
    var channels: [4]u8 = .{ 0, 0, 0, 255 };
    switch (digits.len) {
        3 => for (digits, channels[0..3]) |digit, *channel| {
            channel.* = try hex(digit) * 17;
        },
        6, 8 => for (channels[0 .. digits.len / 2], 0..) |*channel, index| {
            channel.* = try hex(digits[2 * index]) * 16 + try hex(digits[2 * index + 1]);
        },
        else => return error.InvalidValue,
    }
    return .{ .r = channels[0], .g = channels[1], .b = channels[2], .a = channels[3] };
}

/// A whole number of pixels: `12px`, or `0`, which needs no unit.
pub fn pixels(comptime T: type, text: []const u8) Error!T {
    if (std.mem.eql(u8, text, "0")) return 0;
    if (!std.mem.endsWith(u8, text, "px")) return error.InvalidValue;
    return std.fmt.parseInt(T, text[0 .. text.len - 2], 10) catch error.InvalidValue;
}

fn hex(digit: u8) Error!u8 {
    return std.fmt.charToDigit(digit, 16) catch error.InvalidValue;
}
