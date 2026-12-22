const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const core = @import("infrastructure/ui/platform/xkb/core.zig");
const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");

const shift = keymaps.bit(.shift);
const lock = keymaps.bit(.lock);
const mod2 = keymaps.bit(.mod2);
const mod5 = keymaps.bit(.mod5);

const escape = 0xff1b;
const level3 = 0xfe03;
const num_lock = 0xff7f;
const kp_end = 0xff9c;
const kp_1 = 0xffb1;

/// One group, as XKB writes it: the first two levels again, then the levels three and four.
const one_group = [_]u32{
    escape, 0, escape, 0, 0, 0, 0, 0, // 8
    'a', 'A', 'a', 'A', 0xe6, 0xc6, 0, 0, // 9
    level3, 0, level3, 0, 0, 0, 0, 0, // 10
    num_lock, 0, num_lock, 0, 0, 0, 0, 0, // 11
    kp_end, kp_1, kp_end, kp_1, 0, 0, 0, 0, // 12
    0xffe1, 0, 0xffe1, 0, 0, 0, 0, 0, // 13: Shift_L
    0, 0, 0, 0, 0, 0, 0, 0, // 14: none
    '1', '!', '1', '!', 0xb9, 0xa1, 0, 0, // 15
    'q', 'Q', 'q', 'Q', '@', 0, 0, 0, // 16
    kp_end, kp_1, kp_end, kp_1, 'x', 'y', 0, 0, // 17
};

/// Shift on 13; Num_Lock on Mod2, with a code past the keys; the key with nothing on Mod3; AltGr on Mod5.
const modifiers = [_]u8{ 13, 0, 0, 0, 0, 0, 0, 0, 11, 200, 14, 0, 0, 0, 10, 0 };

fn sym(map: keymaps.Keymap, code: u32, mods: u32, group: u32) u32 {
    return map.translate(code, .{ .mods = mods, .group = group }).sym;
}

test "a layout of one group: the automatic types, AltGr's level three and the keypad of Num_Lock" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const map = try core.keymap(arena.allocator(), .{ .first = 8, .per = 8, .keysyms = &one_group, .per_modifier = 2, .modifiers = &modifiers });
    try equal(@as(u32, escape), sym(map, 8, shift, 0));
    try equal(@as(u32, 'A'), sym(map, 9, shift, 0));
    try equal(@as(u32, 'A'), sym(map, 9, lock, 0));
    try equal(@as(u32, 'a'), sym(map, 9, shift | lock, 0));
    try equal(@as(u32, 0xe6), sym(map, 9, mod5, 0));
    try equal(@as(u32, 0xc6), sym(map, 9, mod5 | shift, 0));
    try equal(@as(u32, 0xc6), sym(map, 9, mod5 | lock, 0));
    try equal(@as(u32, 0xe6), sym(map, 9, mod5 | lock | shift, 0));
    // The group of the event is past the key's only group: it wraps.
    try equal(@as(u32, 'a'), sym(map, 9, 0, 1));
    try equal(@as(u32, kp_end), sym(map, 12, 0, 0));
    try equal(@as(u32, kp_1), sym(map, 12, mod2, 0));
    try equal(@as(u32, kp_end), sym(map, 12, shift, 0));
    try equal(@as(u32, 0xb9), sym(map, 15, mod5, 0));
    try equal(@as(u32, 0xa1), sym(map, 15, mod5 | shift, 0));
    try equal(@as(u32, '@'), sym(map, 16, mod5 | lock, 0));
    try equal(@as(u32, kp_1), sym(map, 17, mod2, 0));
    try equal(@as(u32, 0), sym(map, 14, 0, 0));
    try expect(map.repeats(9));
    try expect(!map.repeats(13));
    try expect(!map.repeats(14));
}

test "two groups when some key's second differs; a key with nothing in it keeps one" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const two = [_]u32{ 'a', 'A', 'b', 'B', escape, 0, 0, 0 };
    const map = try core.keymap(arena.allocator(), .{ .first = 8, .per = 4, .keysyms = &two, .per_modifier = 0, .modifiers = &.{} });
    try equal(@as(u32, 'b'), sym(map, 8, 0, 1));
    try equal(@as(u32, 'B'), sym(map, 8, shift, 1));
    try equal(@as(u32, escape), sym(map, 9, 0, 1));
    try equal(@as(usize, 1), map.keys[9].groups.len);
    // Without AltGr nor Num_Lock, their levels are not reached.
    const four = [_]u32{ 'a', 'A', 'a', 'A', 0xe6, 0xc6, kp_end, kp_1, kp_end, kp_1, 0, 0 };
    const plain = try core.keymap(arena.allocator(), .{ .first = 8, .per = 6, .keysyms = &four, .per_modifier = 0, .modifiers = &.{} });
    try equal(@as(u32, 'A'), sym(plain, 8, shift | mod5, 0));
    try equal(@as(u32, 'A'), sym(plain, 8, lock, 0));
    try equal(@as(u32, kp_end), sym(plain, 9, mod2, 0));
    const empty = try core.keymap(arena.allocator(), .{ .first = 8, .per = 0, .keysyms = &.{}, .per_modifier = 0, .modifiers = &.{} });
    try equal(@as(usize, 8), empty.keys.len);
}
