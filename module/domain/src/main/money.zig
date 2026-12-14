//! Money in cents, with checked arithmetic, the share of installments and the reading of typed text.
const std = @import("std");
const i18n = @import("commons/i18n.zig");
const refusal = @import("refusal.zig");
const spaces = @import("text.zig");

pub const Cents = i64;

/// The greatest value of a leg or item: 9.999.999.999,99.
pub const max_leg: Cents = 999_999_999_999;

pub fn add(a: Cents, b: Cents) error{Overflow}!Cents {
    return std.math.add(Cents, a, b);
}

pub fn sub(a: Cents, b: Cents) error{Overflow}!Cents {
    return std.math.sub(Cents, a, b);
}

pub fn negate(a: Cents) error{Overflow}!Cents {
    return std.math.negate(a);
}

pub fn sum(values: []const Cents) error{Overflow}!Cents {
    var total: Cents = 0;
    for (values) |value| total = try add(total, value);
    return total;
}

/// `amount` in `count` parts, truncated to the cent; what is left goes in the first one.
pub fn split(amount: Cents, count: u16, out: []Cents) void {
    const base = @divTrunc(amount, count);
    @memset(out, base);
    out[0] = amount - base * (count - 1);
}

/// `total / count` rounded half up (away from zero); zero parts give zero.
pub fn halfUp(total: Cents, count: u32) Cents {
    if (count == 0) return 0;
    const quotient = @divTrunc(total, count);
    const twice = @as(i128, @rem(total, count)) * 2;
    if (@abs(twice) < count) return quotient;
    return quotient + std.math.sign(total);
}

pub fn write(w: *std.Io.Writer, file: []const u8, cents: Cents) std.Io.Writer.Error!void {
    try i18n.format.money(w, file, cents);
}

/// The cents of a typed amount, with the separators of the language of `file`; the currency symbol is optional.
pub fn parse(source: []const u8, file: []const u8) refusal.Outcome(Cents) {
    const invalid: refusal.Outcome(Cents) = .{ .refused = refusal.Refusal.validation("money.invalid").with("text", .{ .text = source }) };
    var buffer: [64]u8 = undefined;
    const typed = withoutSymbol(&buffer, source, i18n.term(file, "format.currency.symbol")) orelse return invalid;
    const negative = std.mem.startsWith(u8, typed, "-");
    const parts = split_parts(typed[@intFromBool(negative)..], .{
        .decimal = i18n.term(file, "format.number.decimal")[0],
        .grouping = i18n.term(file, "format.number.thousands")[0],
    }) orelse return invalid;
    const fraction = std.mem.trimEnd(u8, parts.fraction, "0");
    if (fraction.len > 2) return .{ .refused = refusal.Refusal.validation("money.decimals").with("digits", .{ .plain = 2 }) };
    const units = unitsOf(parts.integer) orelse return invalid;
    var cents: Cents = 0;
    for (0..2) |i| cents = cents * 10 + if (i < fraction.len) fraction[i] - '0' else 0;
    const value = units * 100 + cents;
    return .{ .done = if (negative) -value else value };
}

const Separators = struct { decimal: u8, grouping: u8 };
const Parts = struct { integer: []const u8, fraction: []const u8 };

/// `source` without the currency symbol and the spaces of the ends; null when it doesn't fit.
fn withoutSymbol(buffer: []u8, source: []const u8, symbol: []const u8) ?[]const u8 {
    const size = std.mem.replacementSize(u8, source, symbol, "");
    if (size > buffer.len) return null;
    _ = std.mem.replace(u8, source, symbol, "", buffer);
    return spaces.strip(buffer[0..size]);
}

/// The integer (maybe grouped) and decimal digits of an unsigned amount; null when misplaced.
fn split_parts(text: []const u8, separators: Separators) ?Parts {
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
fn unitsOf(integer: []const u8) ?Cents {
    var units: Cents = 0;
    var count: usize = 0;
    for (integer) |byte| {
        if (!std.ascii.isDigit(byte)) continue;
        count += 1;
        if (count > 15) return null;
        units = units * 10 + (byte - '0');
    }
    return units;
}
