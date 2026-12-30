//! The X keysyms by name, their code points and their case, as libxkbcommon has them: the names of x11proto
//! (`keysyms/names.txt`), `U<hex>` and `0x<hex>`; the code point of Latin-1 and of `0x01000000` plus a code point by
//! rule, the others by `keysyms/unicode.txt` (both written by `build/keysyms/update.zig`).
const std = @import("std");

const events = @import("infrastructure/ui/platform/event.zig");

/// No keysym: a level with nothing, or a name not known.
pub const no_symbol: u32 = 0;

/// Lines `<name> <keysym in hex>`, sorted by name.
const names = @embedFile("keysyms/names.txt");
/// Lines of 16 bytes `<keysym, 8 hex> <code point, 6 hex>`, sorted by keysym.
const unicode = @embedFile("keysyms/unicode.txt");
/// Bytes of a line of `unicode`, its line feed included.
const record = 16;

/// What a keysym adds to its code point when it is made from one of 0x100 or more.
const unicode_base: u32 = 0x01000000;

/// The keysym of `name`: a name of x11proto, `U<hex>`, `0x<hex>` or a number; null when it is none of them.
pub fn fromName(name: []const u8) ?u32 {
    if (std.mem.eql(u8, name, "NoSymbol")) return no_symbol;
    if (lookup(name)) |found| return found;
    if (name.len > 1 and name[0] == 'U') {
        const point = std.fmt.parseInt(u21, name[1..], 16) catch return null;
        return fromCodepoint(point);
    }
    return std.fmt.parseInt(u32, name, 0) catch null;
}

/// Binary search of `names`: from the middle byte it goes back to the start of its line. Every line ends with
/// `\n` and has a space.
fn lookup(name: []const u8) ?u32 {
    var low: usize = 0;
    var high = names.len;
    while (low < high) {
        var start = low + (high - low) / 2;
        while (start > low and names[start - 1] != '\n') start -= 1;
        var space = start;
        while (names[space] != ' ') space += 1;
        var end = space;
        while (names[end] != '\n') end += 1;
        switch (std.mem.order(u8, name, names[start..space])) {
            .eq => return hex(u32, names[space + 1 .. end]),
            .lt => high = start,
            .gt => low = end + 1,
        }
    }
    return null;
}

/// The keysym of a code point: the Latin-1 one below 0x100, `0x01000000` plus it above.
pub fn fromCodepoint(point: u21) u32 {
    if (point < 0x100) return point;
    return unicode_base + point;
}

/// What the key types: libxkbcommon's `xkb_keysym_to_utf32`. The keypad's digits and signs are their characters,
/// and the control keys their control character.
pub fn codepoint(sym: u32) ?u21 {
    if ((sym >= 0x20 and sym <= 0x7e) or (sym >= 0xa0 and sym <= 0xff)) return @intCast(sym);
    if (sym >= unicode_base + 0x100 and sym <= unicode_base + 0x10ffff) return @intCast(sym - unicode_base);
    return switch (sym) {
        0xff80 => ' ',
        0xff89 => '\t',
        0xff8d => '\r',
        0xffbd => '=',
        0xffaa...0xffb9 => @intCast(sym & 0x7f),
        0xff08, 0xff09, 0xff0a, 0xff0b, 0xff0d, 0xff1b => @intCast(sym & 0x7f),
        0xffff => 0x7f,
        else => legacy(sym),
    };
}

/// The code point of a keysym of `unicode`, by binary search of its records.
fn legacy(sym: u32) ?u21 {
    var low: usize = 0;
    var high = unicode.len / record;
    while (low < high) {
        const middle = low + (high - low) / 2;
        const line = unicode[middle * record ..][0..record];
        const found = hex(u32, line[0..8]);
        if (found == sym) return hex(u21, line[9..15]);
        if (found < sym) low = middle + 1 else high = middle;
    }
    return null;
}

/// A number of the tables: lower-case hex digits, as the generator writes them.
fn hex(comptime T: type, field: []const u8) T {
    var value: T = 0;
    for (field) |c| value = value * 16 + @as(T, if (c <= '9') c - '0' else c - 'a' + 10);
    return value;
}

/// `sym` as UTF-8, empty when it types nothing.
pub fn text(sym: u32) events.Text {
    var result: events.Text = .{};
    const point = codepoint(sym) orelse return result;
    result.len = std.unicode.utf8Encode(point, &result.bytes) catch return result;
    return result;
}

/// The keysym in upper case, or itself when it has none.
pub fn upper(sym: u32) u32 {
    return convert(sym, upperCodepoint);
}

/// The keysym in lower case, or itself when it has none.
pub fn lower(sym: u32) u32 {
    return convert(sym, lowerCodepoint);
}

/// The keysym of the other case is the one of its code point (`fromCodepoint`), also for a keysym of `unicode`: the
/// same character, by another number than libxkbcommon's.
fn convert(sym: u32, how: *const fn (u21) u21) u32 {
    if (sym >= 0xff00 and sym < unicode_base) return sym;
    const point = codepoint(sym) orelse return sym;
    const changed = how(point);
    if (changed == point) return sym;
    return fromCodepoint(changed);
}

/// A letter in lower case that has an upper one.
pub fn isLower(sym: u32) bool {
    return upper(sym) != sym;
}

/// A letter in upper case that has a lower one.
pub fn isUpper(sym: u32) bool {
    return lower(sym) != sym;
}

/// The keys of the keypad: `KP_Space` to `KP_Equal`.
pub fn isKeypad(sym: u32) bool {
    return sym >= 0xff80 and sym <= 0xffbd;
}

/// The keysyms of modifiers, which a Compose sequence lets through: Shift to Hyper, the ISO locks and levels,
/// `Mode_switch` and `Num_Lock`.
pub fn isModifier(sym: u32) bool {
    return (sym >= 0xffe1 and sym <= 0xffee) or (sym >= 0xfe01 and sym <= 0xfe13) or sym == 0xff7e or sym == 0xff7f;
}

/// The pairs whose upper case is the code point before (`Ā ā`: the even one is upper), in the alphabets with case
/// by pairs; with `odd`, the odd one is upper (`Ĺ ĺ`).
const Pairs = struct { first: u21, last: u21, odd: bool = false };
/// The ranges of `Pairs`: Latin, Greek and Coptic, Cyrillic, and the additional Latin.
const pairs = [_]Pairs{
    .{ .first = 0x100, .last = 0x12f },
    .{ .first = 0x132, .last = 0x137 },
    .{ .first = 0x139, .last = 0x148, .odd = true },
    .{ .first = 0x14a, .last = 0x177 },
    .{ .first = 0x179, .last = 0x17e, .odd = true },
    .{ .first = 0x3d8, .last = 0x3ef },
    .{ .first = 0x460, .last = 0x481 },
    .{ .first = 0x48a, .last = 0x4bf },
    .{ .first = 0x4c1, .last = 0x4ce, .odd = true },
    .{ .first = 0x4d0, .last = 0x52f },
    .{ .first = 0x1e00, .last = 0x1e95 },
    .{ .first = 0x1ea0, .last = 0x1eff },
};

/// The blocks where lower case is upper case plus `offset`.
const Shifted = struct { first: u21, last: u21, offset: u21 };
/// The blocks of `Shifted`, by their upper case: Latin, Greek, Cyrillic, Armenian and the wide Latin.
const shifted = [_]Shifted{
    .{ .first = 'A', .last = 'Z', .offset = 0x20 },
    .{ .first = 0xc0, .last = 0xd6, .offset = 0x20 },
    .{ .first = 0xd8, .last = 0xde, .offset = 0x20 },
    .{ .first = 0x388, .last = 0x38a, .offset = 0x25 },
    .{ .first = 0x38e, .last = 0x38f, .offset = 0x3f },
    .{ .first = 0x391, .last = 0x3a1, .offset = 0x20 },
    .{ .first = 0x3a3, .last = 0x3ab, .offset = 0x20 },
    .{ .first = 0x400, .last = 0x40f, .offset = 0x50 },
    .{ .first = 0x410, .last = 0x42f, .offset = 0x20 },
    .{ .first = 0x531, .last = 0x556, .offset = 0x30 },
    .{ .first = 0xff21, .last = 0xff3a, .offset = 0x20 },
};

/// The pairs that follow no block: upper, lower.
const singles = [_][2]u21{
    .{ 0x178, 0xff },  .{ 0x386, 0x3ac }, .{ 0x38c, 0x3cc }, .{ 0x1e9e, 0xdf },
    .{ 0x3f9, 0x3f2 }, .{ 0x3f7, 0x3f8 }, .{ 0x3fa, 0x3fb },
};

/// The letters with an upper case of their own but none to come back to (`ſ` is `S`, `ϰ` is `Κ`): upper, lower.
const upper_only = [_][2]u21{
    .{ 'S', 0x17f },   .{ 0x392, 0x3d0 }, .{ 0x398, 0x3d1 }, .{ 0x3a6, 0x3d5 },
    .{ 0x3a0, 0x3d6 }, .{ 0x39a, 0x3f0 }, .{ 0x3a1, 0x3f1 }, .{ 0x395, 0x3f5 },
};

/// The other way: `ϴ` is `θ` in lower case. Upper, lower.
const lower_only = [_][2]u21{.{ 0x3f4, 0x3b8 }};

/// The upper case of the alphabets above (Latin, Greek, Cyrillic, Armenian, the wide Latin); others stay.
/// The final sigma stays: libxkbcommon has no upper case for it.
pub fn upperCodepoint(point: u21) u21 {
    for (shifted) |block| {
        if (point >= block.first + block.offset and point <= block.last + block.offset) return point - block.offset;
    }
    for (singles ++ upper_only) |single| {
        if (single[1] == point) return single[0];
    }
    return paired(point, false);
}

/// The lower case of the alphabets above; others stay.
pub fn lowerCodepoint(point: u21) u21 {
    for (shifted) |block| {
        if (point >= block.first and point <= block.last) return point + block.offset;
    }
    for (singles ++ lower_only) |single| {
        if (single[0] == point) return single[1];
    }
    return paired(point, true);
}

/// `point` in the other case of its pair, toward lower or upper.
fn paired(point: u21, toward_lower: bool) u21 {
    for (pairs) |pair| {
        if (point < pair.first or point > pair.last) continue;
        const is_upper = (point % 2 == 1) == pair.odd;
        if (is_upper and toward_lower and point < pair.last) return point + 1;
        if (!is_upper and !toward_lower and point > pair.first) return point - 1;
        return point;
    }
    return point;
}
