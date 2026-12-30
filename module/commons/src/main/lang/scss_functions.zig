//! The functions of Sass this subset has, by the name of their module (`math.div`, after `@use "sass:math"`) and, those
//! that have one that is not also of CSS, by the global one (`percentage`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const Error = @import("lang/scss_text.zig").Error;
const values = @import("lang/scss_value.zig");
const Value = values.Value;

/// Null: with these arguments it is the function of CSS.
const Call = *const fn (a: Allocator, given: []const Value) Error!?Value;

/// A function by its two names, empty when it doesn't have one; it takes from `least` to `most` arguments.
const Function = struct { module: []const u8, global: []const u8 = "", least: usize, most: usize, call: Call };

/// Every function of Sass this subset has, where `call` looks for them.
const functions = [_]Function{
    .{ .module = "math.div", .least = 2, .most = 2, .call = div },
    .{ .module = "math.round", .least = 1, .most = 1, .call = stepped(.round) },
    .{ .module = "math.floor", .least = 1, .most = 1, .call = stepped(.floor) },
    .{ .module = "math.ceil", .least = 1, .most = 1, .call = stepped(.ceil) },
    .{ .module = "math.abs", .least = 1, .most = 1, .call = stepped(.abs) },
    .{ .module = "math.percentage", .global = "percentage", .least = 1, .most = 1, .call = percentage },
    .{ .module = "color.mix", .global = "mix", .least = 2, .most = 3, .call = mix },
    .{ .module = "", .global = "rgba", .least = 1, .most = 4, .call = rgba },
    .{ .module = "list.length", .global = "length", .least = 1, .most = 1, .call = length },
    .{ .module = "list.nth", .global = "nth", .least = 2, .most = 2, .call = nth },
    .{ .module = "map.get", .global = "map-get", .least = 2, .most = 2, .call = mapGet },
    .{ .module = "map.has-key", .global = "map-has-key", .least = 2, .most = 2, .call = mapHasKey },
    .{ .module = "map.keys", .global = "map-keys", .least = 1, .most = 1, .call = mapSide(.key) },
    .{ .module = "map.values", .global = "map-values", .least = 1, .most = 1, .call = mapSide(.value) },
    .{ .module = "map.merge", .global = "map-merge", .least = 2, .most = 2, .call = mapMerge },
    .{ .module = "string.unquote", .global = "unquote", .least = 1, .most = 1, .call = unquote },
    .{ .module = "string.quote", .global = "quote", .least = 1, .most = 1, .call = quote },
    .{ .module = "", .global = "if", .least = 3, .most = 3, .call = choose },
};

/// The modules of `@use "sass:…"`.
pub const modules = [_][]const u8{ "math", "color", "list", "map", "string" };

/// The result of `name`, a global name or, with its dot, of a module; null when it is not of Sass.
pub fn call(a: Allocator, name: []const u8, given: []const Value) Error!?Value {
    for (functions) |function| {
        if (!std.mem.eql(u8, name, function.module) and !std.mem.eql(u8, name, function.global)) continue;
        if (given.len < function.least or given.len > function.most) return error.WrongArguments;
        return function.call(a, given);
    }
    return null;
}

fn div(_: Allocator, given: []const Value) Error!?Value {
    return try values.divide(given[0], given[1]);
}

fn stepped(comptime kind: enum { round, floor, ceil, abs }) Call {
    return struct {
        fn run(_: Allocator, given: []const Value) Error!?Value {
            const number = try values.numberOf(given[0]);
            const value = switch (kind) {
                .round => @floor(number.value + 0.5),
                .floor => @floor(number.value),
                .ceil => @ceil(number.value),
                .abs => @abs(number.value),
            };
            return .{ .number = .{ .value = value, .unit = number.unit } };
        }
    }.run;
}

fn percentage(_: Allocator, given: []const Value) Error!?Value {
    const number = try values.numberOf(given[0]);
    if (number.unit.len > 0) return error.IncompatibleUnits;
    return .{ .number = .{ .value = number.value * 100, .unit = "%" } };
}

fn colorOf(value: Value) Error!values.Color {
    return if (value == .color) value.color else error.WrongType;
}

/// A part from 0 to 1, written `0.4` or `40%`.
fn share(value: Value) Error!f64 {
    const number = try values.numberOf(value);
    const part = if (std.mem.eql(u8, number.unit, "%")) number.value / 100 else number.value;
    return if (part < 0 or part > 1) error.OutOfRange else part;
}

/// A part that has to be written `40%`.
fn percent(value: Value) Error!f64 {
    if (!std.mem.eql(u8, (try values.numberOf(value)).unit, "%")) return error.IncompatibleUnits;
    return share(value);
}

/// Sass's: the weight takes the difference of the alphas into account.
fn mix(_: Allocator, given: []const Value) Error!?Value {
    const one, const other = .{ try colorOf(given[0]), try colorOf(given[1]) };
    const part = if (given.len == 3) try percent(given[2]) else 0.5;
    const weight = part * 2 - 1;
    const apart = one.alpha - other.alpha;
    const leaning = if (weight * apart == -1) weight else (weight + apart) / (1 + weight * apart);
    const left = (leaning + 1) / 2;
    const right = 1 - left;
    return .{ .color = .{
        .r = one.r * left + other.r * right,
        .g = one.g * left + other.g * right,
        .b = one.b * left + other.b * right,
        .alpha = one.alpha * part + other.alpha * (1 - part),
    } };
}

/// `rgba($color, $alpha)`; with the channels, it is CSS's.
fn rgba(_: Allocator, given: []const Value) Error!?Value {
    if (given.len != 2 or given[0] != .color) return null;
    var color = given[0].color;
    color.alpha = try share(given[1]);
    color.text = "";
    return .{ .color = color };
}

fn length(a: Allocator, given: []const Value) Error!?Value {
    return .{ .number = .{ .value = @floatFromInt((try given[0].items(a)).len) } };
}

/// Counted from 1, or from the end when negative.
fn nth(a: Allocator, given: []const Value) Error!?Value {
    const items = try given[0].items(a);
    const place = (try values.numberOf(given[1])).value;
    const count: f64 = @floatFromInt(items.len);
    if (@abs(place) < 1 or @abs(place) > count or place != @trunc(place)) return error.OutOfRange;
    const index: usize = @intFromFloat(if (place > 0) place - 1 else count + place);
    return items[index];
}

/// The entries of a map; `()` is an empty one too.
fn entriesOf(value: Value) Error![]const values.Entry {
    if (value == .map) return value.map;
    return if (value == .list and value.list.items.len == 0) &.{} else error.WrongType;
}

fn mapGet(_: Allocator, given: []const Value) Error!?Value {
    return values.get(try entriesOf(given[0]), given[1]) orelse .none;
}

fn mapHasKey(_: Allocator, given: []const Value) Error!?Value {
    return .{ .boolean = values.get(try entriesOf(given[0]), given[1]) != null };
}

fn mapSide(comptime side: std.meta.FieldEnum(values.Entry)) Call {
    return struct {
        fn run(a: Allocator, given: []const Value) Error!?Value {
            const entries = try entriesOf(given[0]);
            const items = try a.alloc(Value, entries.len);
            for (entries, items) |entry, *item| item.* = @field(entry, @tagName(side));
            return .{ .list = .{ .items = items, .comma = true } };
        }
    }.run;
}

/// The entries of the first with those of the second, which win.
fn mapMerge(a: Allocator, given: []const Value) Error!?Value {
    const over = try entriesOf(given[1]);
    var merged: std.ArrayList(values.Entry) = .empty;
    for (try entriesOf(given[0])) |entry| {
        try merged.append(a, .{ .key = entry.key, .value = values.get(over, entry.key) orelse entry.value });
    }
    for (over) |entry| {
        if (values.get(merged.items, entry.key) == null) try merged.append(a, entry);
    }
    return .{ .map = merged.items };
}

fn unquote(_: Allocator, given: []const Value) Error!?Value {
    if (given[0] != .text) return error.WrongType;
    return Value.plain(given[0].text.bytes);
}

fn quote(_: Allocator, given: []const Value) Error!?Value {
    if (given[0] != .text) return error.WrongType;
    const text = given[0].text;
    return .{ .text = .{ .bytes = text.bytes, .quote = if (text.quote == 0) '"' else text.quote } };
}

/// `if($condition, $then, $else)`.
fn choose(_: Allocator, given: []const Value) Error!?Value {
    return if (given[0].truthy()) given[1] else given[2];
}
