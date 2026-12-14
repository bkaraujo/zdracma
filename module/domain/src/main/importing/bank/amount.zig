//! An amount as the banks write it: `1.234,56`, with `R$` or not, negative with a `-` before or after it or a `D`
//! (debit) after it; a `C` (credit) or a `*` after it changes nothing.
const std = @import("std");
const money = @import("money.zig");
const texts = @import("importing/bank/texts.zig");
const Allocator = std.mem.Allocator;

/// The amount `source` is, whole; null when it is not one.
pub fn of(a: Allocator, source: []const u8) Allocator.Error!?money.Cents {
    var rest = try texts.plain(a, source);
    var negative = take(&rest, "-");
    _ = take(&rest, " ");
    if (take(&rest, "R$")) _ = take(&rest, " ");
    if (rest.len > 0 and std.mem.findScalar(u8, "-CD*", rest[rest.len - 1]) != null) {
        negative = negative or rest[rest.len - 1] == '-' or rest[rest.len - 1] == 'D';
        rest = std.mem.trimEnd(u8, rest[0 .. rest.len - 1], " ");
    }
    const cents = digitsOf(rest) orelse return null;
    return if (negative) -cents else cents;
}

fn take(rest: *[]const u8, prefix: []const u8) bool {
    if (!std.mem.startsWith(u8, rest.*, prefix)) return false;
    rest.* = rest.*[prefix.len..];
    return true;
}

/// `d{1,3}(.ddd)*,dd` in cents; null when out of that shape, or too great for the ledger.
fn digitsOf(text: []const u8) ?money.Cents {
    if (text.len < 4 or text[text.len - 3] != ',') return null;
    const whole = text[0 .. text.len - 3];
    var result: money.Cents = 0;
    for (whole, 0..) |c, i| {
        // Every fourth from the end is a dot.
        if ((whole.len - i) % 4 == 0) {
            if (c != '.' or i == 0) return null;
            continue;
        }
        result = addDigit(result, c) orelse return null;
    }
    for (text[text.len - 2 ..]) |c| result = addDigit(result, c) orelse return null;
    return result;
}

fn addDigit(value: money.Cents, c: u8) ?money.Cents {
    if (!std.ascii.isDigit(c) or value > money.max_leg) return null;
    return value * 10 + (c - '0');
}
