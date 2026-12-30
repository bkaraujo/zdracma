//! Money in cents: a value of its own, with its arithmetic, the share in parts, the reading of typed text and the writing.
const std = @import("std");

const i18n = @import("i18n.zig");
const texts = @import("text.zig");

/// An amount in cents, which may be negative. It does not say its currency: the symbol is of the language.
pub const Money = struct {
    cents: i64,

    pub const zero: Money = .{ .cents = 0 };

    pub const ParseError = error{ Invalid, TooManyDecimals };

    pub fn of(cents: i64) Money {
        return .{ .cents = cents };
    }

    /// For amounts already bounded by the rules of who holds them: overflow is a bug.
    pub fn plus(self: Money, other: Money) Money {
        return of(self.cents + other.cents);
    }

    pub fn minus(self: Money, other: Money) Money {
        return of(self.cents - other.cents);
    }

    /// The smallest amount there is, which has no opposite, becomes the largest.
    pub fn negated(self: Money) Money {
        return of(0 -| self.cents);
    }

    /// For amounts from outside: overflow is an error.
    pub fn add(self: Money, other: Money) error{Overflow}!Money {
        return of(try std.math.add(i64, self.cents, other.cents));
    }

    pub fn sub(self: Money, other: Money) error{Overflow}!Money {
        return of(try std.math.sub(i64, self.cents, other.cents));
    }

    pub fn negate(self: Money) error{Overflow}!Money {
        return of(try std.math.negate(self.cents));
    }

    pub fn sum(values: []const Money) error{Overflow}!Money {
        var total: Money = .zero;
        for (values) |value| total = try total.add(value);
        return total;
    }

    pub fn order(self: Money, other: Money) std.math.Order {
        return std.math.order(self.cents, other.cents);
    }

    pub fn eql(self: Money, other: Money) bool {
        return self.cents == other.cents;
    }

    pub fn isZero(self: Money) bool {
        return self.cents == 0;
    }

    pub fn isPositive(self: Money) bool {
        return self.cents > 0;
    }

    pub fn isNegative(self: Money) bool {
        return self.cents < 0;
    }

    pub fn magnitude(self: Money) Money {
        return if (self.isNegative()) self.negated() else self;
    }

    /// In `count` parts, truncated to the cent; what is left goes in the first one. In zero parts nothing is written.
    pub fn split(self: Money, count: u16, out: []Money) void {
        if (count == 0) return;
        const base = @divTrunc(self.cents, count);
        @memset(out, of(base));
        out[0] = of(self.cents - base * (count - 1));
    }

    /// Divided by `count`, rounded half up (away from zero); zero parts give zero.
    pub fn halfUp(self: Money, count: u32) Money {
        if (count == 0) return .zero;
        const quotient = @divTrunc(self.cents, count);
        const twice = @as(i128, @rem(self.cents, count)) * 2;
        if (@abs(twice) < count) return of(quotient);
        return of(quotient + std.math.sign(self.cents));
    }

    /// What this is of `whole` in hundredths of a percent (4950 is 49,50%), half up; 0 when `whole` is not above zero.
    /// The only rounding of a percentage: every screen shows the same.
    pub fn shareOf(self: Money, whole: Money) i64 {
        if (whole.cents <= 0) return 0;
        const twice = @as(i128, whole.cents) * 2;
        return std.math.lossyCast(i64, @divFloor(@as(i128, self.cents) * 20_000 + whole.cents, twice));
    }

    pub fn write(self: Money, w: *std.Io.Writer, file: []const u8) std.Io.Writer.Error!void {
        try i18n.format.money(w, file, self);
    }

    /// A typed amount, with the separators of the language of `file`; the currency symbol is optional,
    /// before or after the sign (`-R$ 10,00`, as `write` does, or `R$ -10,00`).
    pub fn parse(source: []const u8, file: []const u8) ParseError!Money {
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
        return of(if (negative) -value else value);
    }
};

/// Those of the language: `decimal` before the cents, `grouping` between the thousands.
const Separators = struct { decimal: u8, grouping: u8 };
/// An unsigned amount as typed: `integer` may still have its separators; `fraction` is empty when there is none.
const Parts = struct { integer: []const u8, fraction: []const u8 };

/// `source` without the currency symbol and the spaces of the ends; null when it doesn't fit.
fn withoutSymbol(buffer: []u8, source: []const u8, symbol: []const u8) ?[]const u8 {
    const size = std.mem.replacementSize(u8, source, symbol, "");
    if (size > buffer.len) return null;
    _ = std.mem.replace(u8, source, symbol, "", buffer);

    return texts.strip(buffer[0..size]);
}

/// The integer (maybe grouped) and decimal digits of an unsigned amount; null when misplaced.
fn partsOf(text: []const u8, separators: Separators) ?Parts {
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
