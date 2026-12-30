//! Money as text, in the language of the messages: writing it, and reading what was typed.
const std = @import("std");

const i18n = @import("i18n.zig");
const types = @import("money/types.zig");
const Money = types.Money;
const texts = @import("text.zig");

pub fn write(self: Money, w: *std.Io.Writer, file: []const u8) std.Io.Writer.Error!void {
    try i18n.format.money(w, file, self);
}

/// A typed amount, with the separators of the language of `file`; the currency symbol is optional,
/// before or after the sign (`-R$ 10,00`, as `write` does, or `R$ -10,00`).
pub fn parse(source: []const u8, file: []const u8) Money.ParseError!Money {
    var buffer: [64]u8 = undefined;
    const typed = withoutSymbol(&buffer, source, i18n.term(file, "format.currency.symbol")) orelse return error.Invalid;
    const negative = std.mem.startsWith(u8, typed, "-");
    const unsigned = texts.strip(typed[@intFromBool(negative)..]);
    const parts = partsOf(unsigned, .{
        .decimal = i18n.term(file, "format.number.decimal")[0],
        .grouping = i18n.term(file, "format.number.thousands")[0],
    }) orelse return error.Invalid;
    const fraction = std.mem.trimEnd(u8, parts.fraction, "0");
    if (fraction.len > 2) return error.TooManyDecimals;
    const units = unitsOf(parts.integer) orelse return error.Invalid;
    var cents: i64 = 0;
    for (0..2) |i| cents = cents * 10 + if (i < fraction.len) fraction[i] - '0' else 0;
    const value = units * 100 + cents;
    return .of(if (negative) -value else value);
}

/// `source` without the currency symbol and the spaces of the ends; null when it doesn't fit.
fn withoutSymbol(buffer: []u8, source: []const u8, symbol: []const u8) ?[]const u8 {
    const size = std.mem.replacementSize(u8, source, symbol, "");
    if (size > buffer.len) return null;
    _ = std.mem.replace(u8, source, symbol, "", buffer);

    return texts.strip(buffer[0..size]);
}

/// The integer (maybe grouped) and decimal digits of an unsigned amount; null when misplaced.
fn partsOf(text: []const u8, separators: types.Separators) ?types.Parts {
    if (std.mem.indexOfScalar(u8, text, separators.decimal)) |at| {
        const integer = text[0..at];
        const fraction = text[at + 1 ..];
        if (!digits(fraction)) return null;
        if (!digits(integer) and !grouped(integer, separators.grouping)) return null;
        return .{ .integer = integer, .fraction = fraction };
    }
    if (digits(text) or grouped(text, separators.grouping)) return .{ .integer = text, .fraction = "" };
    // Without groups of three, the grouping separator marks the decimals.
    const at = std.mem.indexOfScalar(u8, text, separators.grouping) orelse return null;
    if (!digits(text[0..at]) or !digits(text[at + 1 ..])) return null;
    return .{ .integer = text[0..at], .fraction = text[at + 1 ..] };
}

fn digits(text: []const u8) bool {
    for (text) |byte| {
        if (!std.ascii.isDigit(byte)) return false;
    }
    return text.len > 0;
}

/// Groups of three after one to three digits, the first other than zero.
fn grouped(text: []const u8, separator: u8) bool {
    var groups = std.mem.splitScalar(u8, text, separator);
    const head = groups.first();
    if (!digits(head) or head.len > 3 or head[0] == '0') return false;
    var found = false;
    while (groups.next()) |group| {
        if (group.len != 3 or !digits(group)) return false;
        found = true;
    }
    return found;
}

/// Up to 15 integer digits, ignoring what separates the groups.
fn unitsOf(integer: []const u8) ?i64 {
    var units: i64 = 0;
    var count: usize = 0;
    for (integer) |byte| {
        if (!std.ascii.isDigit(byte)) continue;
        count += 1;
        if (count > 15) return null;
        units = units * 10 + (byte - '0');
    }
    return units;
}
