//! The values of SCSS (numbers with units, colors, texts, lists, maps) and what the operators do with them.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Error = @import("lang/scss_text.zig").Error;

/// A number and its unit, `%` included; empty when it has none.
pub const Number = struct { value: f64, unit: []const u8 = "" };

/// Channels from 0 to 255, `alpha` from 0 to 1. `text` is how it was written, while nothing changes it.
pub const Color = struct { r: f64, g: f64, b: f64, alpha: f64 = 1, text: []const u8 = "" };

/// `quote` is the mark around it; zero, none. The bytes are as written, escapes included.
pub const Text = struct { bytes: []const u8, quote: u8 = 0 };

/// Values separated by commas or, with `comma` off, by spaces.
pub const List = struct { items: []const Value, comma: bool };

/// A key of a map and its value.
pub const Entry = struct { key: Value, value: Value };

/// What an expression results in. It owns nothing: its slices are of the sheet or of the allocator of the evaluation.
pub const Value = union(enum) {
    number: Number,
    color: Color,
    text: Text,
    list: List,
    map: []const Entry,
    boolean: bool,
    /// `null`: a declaration with it is left out.
    none,

    pub fn plain(bytes: []const u8) Value {
        return .{ .text = .{ .bytes = bytes } };
    }

    pub fn truthy(self: Value) bool {
        return switch (self) {
            .none => false,
            .boolean => |value| value,
            else => true,
        };
    }

    /// What it is a list of: a map, of pairs; any other value, of itself.
    pub fn items(self: Value, a: Allocator) Error![]const Value {
        switch (self) {
            .list => |list| return list.items,
            .map => |entries| {
                const pairs = try a.alloc(Value, entries.len);
                for (entries, pairs) |entry, *pair| {
                    pair.* = .{ .list = .{ .items = try a.dupe(Value, &.{ entry.key, entry.value }), .comma = false } };
                }
                return pairs;
            },
            else => return a.dupe(Value, &.{self}),
        }
    }
};

/// `#…` as a color; null when the digits aren't those of one.
pub fn hex(text: []const u8) ?Color {
    const css = @import("lang/css.zig");
    const found = css.color(text) catch return null;
    return .{
        .r = @floatFromInt(found.r),
        .g = @floatFromInt(found.g),
        .b = @floatFromInt(found.b),
        .alpha = @as(f64, @floatFromInt(found.a)) / 255,
        .text = text,
    };
}

/// As CSS or, with `quotes` off, as an interpolation writes it.
pub fn write(a: Allocator, value: Value, quotes: bool) Error![]const u8 {
    return switch (value) {
        .number => |number| std.fmt.allocPrint(a, "{d}{s}", .{ rounded(number.value), number.unit }),
        .color => |color| writeColor(a, color),
        .text => |text| if (quotes and text.quote != 0) std.fmt.allocPrint(a, "{c}{s}{c}", .{ text.quote, text.bytes, text.quote }) else text.bytes,
        .boolean => |flag| if (flag) "true" else "false",
        .none => "",
        .map => error.WrongType,
        .list => |list| {
            var parts: std.ArrayList([]const u8) = .empty;
            for (list.items) |item| {
                if (item != .none) try parts.append(a, try write(a, item, quotes));
            }
            return std.mem.join(a, if (list.comma) ", " else " ", parts.items);
        },
    };
}

fn writeColor(a: Allocator, color: Color) Error![]const u8 {
    if (color.text.len > 0) return color.text;
    const r, const g, const b = .{ channel(color.r), channel(color.g), channel(color.b) };
    if (color.alpha >= 1) return std.fmt.allocPrint(a, "#{x:0>2}{x:0>2}{x:0>2}", .{ r, g, b });
    return std.fmt.allocPrint(a, "rgba({d}, {d}, {d}, {d})", .{ r, g, b, rounded(color.alpha) });
}

fn channel(value: f64) u8 {
    return @intFromFloat(@round(std.math.clamp(value, 0, 255)));
}

/// With the 10 places Sass keeps, and no `-0`.
fn rounded(value: f64) f64 {
    return @round(value * 1e10) / 1e10 + 0;
}

pub fn equal(left: Value, right: Value) bool {
    if (std.meta.activeTag(left) != std.meta.activeTag(right)) return false;
    switch (left) {
        .number => |number| {
            const other = right.number;
            return rounded(number.value) == rounded(other.value) and std.mem.eql(u8, number.unit, other.unit);
        },
        .color => |color| {
            const other = right.color;
            return color.r == other.r and color.g == other.g and color.b == other.b and color.alpha == other.alpha;
        },
        .text => |text| return std.mem.eql(u8, text.bytes, right.text.bytes),
        .boolean => |flag| return flag == right.boolean,
        .none => return true,
        .list => |list| {
            if (list.items.len != right.list.items.len) return false;
            for (list.items, right.list.items) |one, other| {
                if (!equal(one, other)) return false;
            }
            return true;
        },
        .map => |entries| {
            if (entries.len != right.map.len) return false;
            for (entries) |entry| {
                const other = get(right.map, entry.key) orelse return false;
                if (!equal(entry.value, other)) return false;
            }
            return true;
        },
    }
}

/// The value of `key` in a map.
pub fn get(entries: []const Entry, key: Value) ?Value {
    for (entries) |entry| {
        if (equal(entry.key, key)) return entry.value;
    }
    return null;
}

pub fn numberOf(value: Value) Error!Number {
    return if (value == .number) value.number else error.WrongType;
}

/// The unit of two numbers added or compared: the same, or the one that has it.
fn shared(left: Number, right: Number) Error![]const u8 {
    if (left.unit.len == 0) return right.unit;
    if (right.unit.len == 0 or std.mem.eql(u8, left.unit, right.unit)) return left.unit;
    return error.IncompatibleUnits;
}

pub fn compare(left: Value, right: Value) Error!std.math.Order {
    const one, const other = .{ try numberOf(left), try numberOf(right) };
    _ = try shared(one, other);
    return std.math.order(rounded(one.value), rounded(other.value));
}

/// `left + right`: numbers, or texts put together (quoted as the left one).
pub fn add(a: Allocator, left: Value, right: Value) Error!Value {
    if (left == .number and right == .number) {
        return .{ .number = .{ .value = left.number.value + right.number.value, .unit = try shared(left.number, right.number) } };
    }
    const quote = if (left == .text) left.text.quote else if (right == .text) right.text.quote else return error.WrongType;
    const bytes = try std.mem.concat(a, u8, &.{ try write(a, left, false), try write(a, right, false) });
    return .{ .text = .{ .bytes = bytes, .quote = quote } };
}

pub fn subtract(left: Value, right: Value) Error!Value {
    const one, const other = .{ try numberOf(left), try numberOf(right) };
    return .{ .number = .{ .value = one.value - other.value, .unit = try shared(one, other) } };
}

pub fn multiply(left: Value, right: Value) Error!Value {
    const one, const other = .{ try numberOf(left), try numberOf(right) };
    if (one.unit.len > 0 and other.unit.len > 0) return error.IncompatibleUnits;
    return .{ .number = .{ .value = one.value * other.value, .unit = if (one.unit.len > 0) one.unit else other.unit } };
}

/// With the sign of the right one, as Sass.
pub fn modulo(left: Value, right: Value) Error!Value {
    const one, const other = .{ try numberOf(left), try numberOf(right) };
    const unit = try shared(one, other);
    if (other.value == 0) return error.DivisionByZero;
    return .{ .number = .{ .value = one.value - other.value * @floor(one.value / other.value), .unit = unit } };
}

/// `math.div`: the units cancel each other or only the left one has it.
pub fn divide(left: Value, right: Value) Error!Value {
    const one, const other = .{ try numberOf(left), try numberOf(right) };
    if (other.value == 0) return error.DivisionByZero;
    const same = std.mem.eql(u8, one.unit, other.unit);
    if (!same and other.unit.len > 0) return error.IncompatibleUnits;
    return .{ .number = .{ .value = one.value / other.value, .unit = if (same) "" else one.unit } };
}
