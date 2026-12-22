const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

test "keysyms by name: x11proto's, the vendors', Unicode, hex and numbers" {
    try equal(@as(?u32, 0), keysym.fromName("NoSymbol"));
    try equal(@as(?u32, 'a'), keysym.fromName("a"));
    try equal(@as(?u32, '1'), keysym.fromName("1"));
    try equal(@as(?u32, 0xfe51), keysym.fromName("dead_acute"));
    try equal(@as(?u32, 0xfe03), keysym.fromName("ISO_Level3_Shift"));
    try equal(@as(?u32, 0x1008ff12), keysym.fromName("XF86AudioMute"));
    try equal(@as(?u32, 0x1005ff70), keysym.fromName("SunProps"));
    // The first and the last line of the table.
    try equal(@as(?u32, '0'), keysym.fromName("0"));
    try equal(@as(?u32, 0x10001b6), keysym.fromName("zstroke"));
    try equal(@as(?u32, 0x01001e9e), keysym.fromName("U1E9E"));
    try equal(@as(?u32, 0xe1), keysym.fromName("U00E1"));
    try equal(@as(?u32, null), keysym.fromName("Uzz"));
    try equal(@as(?u32, 0x1008ff12), keysym.fromName("0x1008ff12"));
    try equal(@as(?u32, 4242), keysym.fromName("4242"));
    try equal(@as(?u32, null), keysym.fromName("not_a_keysym"));
    try equal(@as(?u32, null), keysym.fromName("!"));
    try equal(@as(?u32, null), keysym.fromName("~~"));
}

test "what a keysym types: Latin-1, Unicode, the keypad, the control keys and the legacy tables" {
    try equal(@as(?u21, 'A'), keysym.codepoint('A'));
    try equal(@as(?u21, 0xe9), keysym.codepoint(0xe9));
    try equal(@as(?u21, 0x101), keysym.codepoint(0x01000101));
    try equal(@as(?u21, ' '), keysym.codepoint(0xff80));
    try equal(@as(?u21, '\t'), keysym.codepoint(0xff89));
    try equal(@as(?u21, '\r'), keysym.codepoint(0xff8d));
    try equal(@as(?u21, '='), keysym.codepoint(0xffbd));
    try equal(@as(?u21, '5'), keysym.codepoint(0xffb5));
    try equal(@as(?u21, 0x08), keysym.codepoint(0xff08));
    try equal(@as(?u21, 0x7f), keysym.codepoint(0xffff));
    // Cyrillic_yu, the first record (Aogonek), keysyms that are not there (dead_acute, 0x10), and one only alike.
    try equal(@as(?u21, 0x44e), keysym.codepoint(0x6c0));
    try equal(@as(?u21, 0x104), keysym.codepoint(0x1a1));
    try equal(@as(?u21, null), keysym.codepoint(0xfe51));
    try equal(@as(?u21, null), keysym.codepoint(0x10));
    try equal(@as(?u21, 0x2022), keysym.codepoint(0xae6));
    try equalStrings("ã", keysym.text(0xe3).slice());
    try equalStrings("", keysym.text(0xfe51).slice());
    // A surrogate is no character.
    try equalStrings("", keysym.text(0x0100d800).slice());
    try equal(@as(u32, 0x01000101), keysym.fromCodepoint(0x101));
    try equal(@as(u32, 0xe3), keysym.fromCodepoint(0xe3));
}

test "the case of keysyms, by their code points" {
    try equal(@as(u32, 'A'), keysym.upper('a'));
    try equal(@as(u32, 'a'), keysym.lower('A'));
    try equal(@as(u32, 0xc7), keysym.upper(0xe7));
    try equal(@as(u32, 0x01000178), keysym.upper(0xff));
    try equal(@as(u32, 0xff), keysym.lower(0x01000178));
    try equal(@as(u32, 0x01001e9e), keysym.upper(0xdf));
    try equal(@as(u32, 'S'), keysym.upper(0x0100017f));
    // Cyrillic_yu is the Unicode keysym of its upper case; the keypad, Escape and a dead key have none.
    try equal(@as(u32, 0x0100042e), keysym.upper(0x6c0));
    try equal(@as(u32, 0xffb5), keysym.upper(0xffb5));
    try equal(@as(u32, 0xfe51), keysym.upper(0xfe51));
    try equal(@as(u32, 0x10), keysym.upper(0x10));
    try expect(keysym.isLower('q') and !keysym.isUpper('q'));
    try expect(keysym.isUpper('Q') and !keysym.isLower('Q'));
    try expect(!keysym.isLower('1') and !keysym.isUpper('1'));
    try expect(keysym.isKeypad(0xffb7) and !keysym.isKeypad('7'));
    for ([_]u32{ 0xffe1, 0xfe03, 0xff7e, 0xff7f }) |sym| try expect(keysym.isModifier(sym));
    try expect(!keysym.isModifier('a'));
}

test "the case of code points: blocks, pairs and the letters that follow neither" {
    const cases = [_][2]u21{
        .{ 'Z', 'z' },     .{ 0xc0, 0xe0 },     .{ 0xde, 0xfe },     .{ 0x100, 0x101 },   .{ 0x139, 0x13a },
        .{ 0x147, 0x148 }, .{ 0x386, 0x3ac },   .{ 0x388, 0x3ad },   .{ 0x38e, 0x3cd },   .{ 0x391, 0x3b1 },
        .{ 0x3a3, 0x3c3 }, .{ 0x3da, 0x3db },   .{ 0x400, 0x450 },   .{ 0x410, 0x430 },   .{ 0x4c1, 0x4c2 },
        .{ 0x531, 0x561 }, .{ 0x1e00, 0x1e01 }, .{ 0x1ea0, 0x1ea1 }, .{ 0xff21, 0xff41 }, .{ 0x3f9, 0x3f2 },
    };
    for (cases) |pair| {
        try equal(pair[0], keysym.upperCodepoint(pair[1]));
        try equal(pair[1], keysym.lowerCodepoint(pair[0]));
    }
    // The final sigma, the last of a pair, a letter alone in its pair's range, and no letter.
    try equal(@as(u21, 0x3c2), keysym.upperCodepoint(0x3c2));
    try equal(@as(u21, 0x12f), keysym.lowerCodepoint(0x12f));
    try equal(@as(u21, 0x100), keysym.upperCodepoint(0x100));
    try equal(@as(u21, 0x3a0), keysym.upperCodepoint(0x3d6));
    try equal(@as(u21, 0x3b8), keysym.lowerCodepoint(0x3f4));
    try equal(@as(u21, 0x2603), keysym.upperCodepoint(0x2603));
    try equal(@as(u21, 0x2603), keysym.lowerCodepoint(0x2603));
}
