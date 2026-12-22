const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const Keymap = keymaps.Keymap;

const shift = keymaps.bit(.shift);
const lock = keymaps.bit(.lock);
const control = keymaps.bit(.control);
const mod5 = keymaps.bit(.mod5);
/// The first virtual modifier, `LevelThree`, which stands for Mod5.
const level3: u32 = 1 << keymaps.first_virtual;

/// Code 10 is a letter of four levels (`a A æ Æ`), 11 a digit of two, 12 a key whose type is not there, 13 one with no
/// groups, 14 one whose level has no keysym; code 15 is past the keys.
const types = [_]keymaps.Type{
    .{ .name = "TWO_LEVEL", .mods = shift, .entries = &.{.{ .mods = shift, .level = 1 }} },
    .{ .name = "FOUR_LEVEL_SEMIALPHABETIC", .mods = shift | lock | mod5, .entries = &.{
        .{ .mods = shift, .level = 1 },
        .{ .mods = lock, .level = 1 },
        .{ .mods = mod5, .level = 2 },
        .{ .mods = shift | mod5, .level = 3 },
        .{ .mods = lock | mod5, .level = 2, .preserve = lock },
    } },
};
const keys = @as([10]keymaps.Key, @splat(.{})) ++ [_]keymaps.Key{
    .{ .groups = &.{.{ .type = 1, .syms = &.{ 'a', 'A', 0xe6, 0xc6 } }}, .repeats = true },
    .{ .groups = &.{ .{ .type = 0, .syms = &.{ '1', '!' } }, .{ .type = 0, .syms = &.{ '2', '@' } } } },
    .{ .groups = &.{.{ .type = 9, .syms = &.{'x'} }} },
    .{},
    .{ .groups = &.{.{ .type = 0, .syms = &.{'z'} }} },
};

fn testKeymap() Keymap {
    return .{ .keys = &keys, .types = &types, .virtual = &.{mod5} };
}

fn sym(map: Keymap, code: u32, mods: u32, group: u32) u32 {
    return map.translate(code, .{ .mods = mods, .group = group }).sym;
}

test "the level of the modifiers, with the caps of Lock when the type does not take it" {
    const map = testKeymap();
    try equal(@as(u32, 'a'), sym(map, 10, 0, 0));
    try equal(@as(u32, 'A'), sym(map, 10, shift, 0));
    try equal(@as(u32, 'A'), sym(map, 10, lock, 0));
    // Shift and Lock: no entry, the first level; both are the type's, so no caps.
    try equal(@as(u32, 'a'), sym(map, 10, shift | lock, 0));
    try equal(@as(u32, 0xe6), sym(map, 10, mod5, 0));
    try equal(@as(u32, 0xe6), sym(map, 10, level3, 0));
    try equal(@as(u32, 0xc6), sym(map, 10, shift | level3, 0));
    // Lock is kept by the entry: the caps make æ upper.
    try equal(@as(u32, 0xc6), sym(map, 10, lock | mod5, 0));
    // A digit has no case; Lock is not of its type.
    try equal(@as(u32, '1'), sym(map, 11, lock, 0));
    try equal(@as(u32, '@'), sym(map, 11, shift, 1));
    // The group wraps around the key's groups.
    try equal(@as(u32, '1'), sym(map, 11, 0, 2));
    try equal(@as(u32, 'x'), sym(map, 12, shift, 0));
    try equal(@as(u32, 0), sym(map, 13, 0, 0));
    try equal(@as(u32, 0), sym(map, 14, shift, 0));
    try equal(@as(u32, 0), sym(map, 15, 0, 0));
    try equal(@as(u32, 0), sym(map, 999, 0, 0));
}

test "what keys type, and Control's characters" {
    const map = testKeymap();
    try equalStrings("æ", map.translate(10, .{ .mods = mod5 }).text.slice());
    try equalStrings("\x01", map.translate(10, .{ .mods = control }).text.slice());
    // Æ is no ASCII character: Control leaves it.
    try equalStrings("Æ", map.translate(10, .{ .mods = control | shift | mod5 }).text.slice());
    try equalStrings("!", map.translate(11, .{ .mods = control | shift }).text.slice());
    try equalStrings("", map.translate(13, .{ .mods = control }).text.slice());
}

test "Control with the characters of the old terminals" {
    const one = [_]keymaps.Type{.{ .name = "ONE_LEVEL" }};
    const cases = [_]struct { u32, []const u8 }{
        .{ '@', "" },     .{ ' ', "" },     .{ '2', "" },     .{ '3', "\x1b" },
        .{ '7', "\x1f" }, .{ '8', "\x7f" }, .{ '/', "\x1f" }, .{ '9', "9" },
    };
    for (cases) |case| {
        const syms = [_]u32{case[0]};
        const groups = [_]keymaps.Group{.{ .syms = &syms }};
        const single = [_]keymaps.Key{.{ .groups = &groups }};
        const map: Keymap = .{ .keys = &single, .types = &one };
        try equalStrings(case[1], map.translate(0, .{ .mods = control }).text.slice());
    }
}

test "repetition and the modifiers of the app, real or virtual" {
    const map = testKeymap();
    try expect(map.repeats(10));
    try expect(!map.repeats(11));
    try expect(!map.repeats(99));
    try equal(@as(u32, mod5 | shift), map.real(level3 | shift));
    const held = map.modifiers(shift | control | keymaps.bit(.mod1) | keymaps.bit(.mod4) | lock);
    try expect(held.shift and held.control and held.alt and held.super and held.caps_lock);
    const none = map.modifiers(level3);
    try expect(!none.shift and !none.alt and !none.super);
}
