//! Reading a rule of `TZ`.
const std = @import("std");

const types = @import("time/zone/types.zig");
const Error = types.Error;
const RuleParser = types.RuleParser;

/// The rule of `TZ` (POSIX): the name and the offset of the standard time, west of UTC positive; then, where there is a
/// summer time, its name, its offset (an hour more without it), and when it starts and ends.
pub fn parseRule(text: []const u8) Error!types.Rule {
    var parser: RuleParser = .{ .text = text };
    try name(&parser);
    const standard = -try time(&parser, 24);
    if (parser.done()) return .{ .standard = standard };
    try name(&parser);
    const own = !parser.done() and parser.peek() != ',';
    const summer = if (own) -try time(&parser, 24) else standard + 3600;
    // Without them, the ones of the United States, as every system does.
    if (parser.done()) parser = .{ .text = ",M3.2.0,M11.1.0" };
    const start = try change(&parser);
    const end = try change(&parser);
    if (!parser.done()) return error.Invalid;
    return .{ .standard = standard, .summer = .{ .offset = summer, .start = start, .end = end } };
}

pub fn done(self: *const RuleParser) bool {
    return self.at >= self.text.len;
}

/// The next character; zero at the end.
pub fn peek(self: *const RuleParser) u8 {
    return if (self.done()) 0 else self.text[self.at];
}

fn skip(self: *RuleParser, char: u8) bool {
    if (self.peek() != char) return false;
    self.at += 1;
    return true;
}

fn name(self: *RuleParser) Error!void {
    if (skip(self, '<')) {
        self.at = (std.mem.indexOfScalarPos(u8, self.text, self.at, '>') orelse return error.Invalid) + 1;
        return;
    }
    const start = self.at;
    while (std.ascii.isAlphabetic(self.peek())) self.at += 1;
    if (self.at - start < 3) return error.Invalid;
}

fn number(self: *RuleParser, least: u16, most: u16) Error!u16 {
    const start = self.at;
    while (std.ascii.isDigit(self.peek())) self.at += 1;
    const value = std.fmt.parseInt(u16, self.text[start..self.at], 10) catch return error.Invalid;
    return if (value < least or value > most) error.Invalid else value;
}

/// Hours, up to `most`, with their minutes and seconds when given, and a sign.
fn time(self: *RuleParser, most: u16) Error!i32 {
    const negative = skip(self, '-');
    if (!negative) _ = skip(self, '+');
    var seconds: i32 = @as(i32, try number(self, 0, most)) * 3600;
    if (skip(self, ':')) seconds += @as(i32, try number(self, 0, 59)) * 60;
    if (skip(self, ':')) seconds += try number(self, 0, 59);
    return if (negative) -seconds else seconds;
}

fn change(self: *RuleParser) Error!types.Change {
    if (!skip(self, ',')) return error.Invalid;
    const found = try day(self);
    return .{ .day = found, .seconds = if (skip(self, '/')) try time(self, 167) else 2 * 3600 };
}

fn day(self: *RuleParser) Error!types.Day {
    if (skip(self, 'J')) return .{ .julian = try number(self, 1, 365) };
    if (!skip(self, 'M')) return .{ .ordinal = try number(self, 0, 365) };
    const month = try number(self, 1, 12);
    if (!skip(self, '.')) return error.Invalid;
    const week = try number(self, 1, 5);
    if (!skip(self, '.')) return error.Invalid;
    return .{ .month = .{ .month = @intCast(month), .week = @intCast(week), .weekday = @intCast(try number(self, 0, 6)) } };
}
