//! The keymap of an X server, from its core tables (`GetKeyboardMapping`, `GetModifierMapping`): the server has
//! already compiled the layout with XKB, and writes each key's two first groups as `G1L1 G1L2 G2L1 G2L2 G1L3 G1L4
//! G2L3 G2L4`. Each group gets libxkbcommon's automatic type; the level three is chosen by the modifier of
//! `ISO_Level3_Shift` (AltGr), the keypad's second level by the one of `Num_Lock`. The types of a few keys the server
//! does not publish (`PC_ALT_LEVEL2` of Print, which Alt makes `Sys_Req`) become the automatic ones: Shift does it.
const std = @import("std");
const Allocator = std.mem.Allocator;

const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const Entry = keymaps.Entry;
const Keymap = keymaps.Keymap;
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

/// The two replies: keysyms by key code from `first`, `per` for each; the key codes of each real modifier (from
/// Shift to Mod5), `per_modifier` for each, 0 where none.
pub const Mapping = struct {
    first: u8,
    per: u8,
    keysyms: []const u32,
    per_modifier: u8,
    modifiers: []const u8,
};

/// The keysym `ISO_Level3_Shift` (AltGr).
const level_three: u32 = 0xfe03;
/// The keysym `Num_Lock`.
const num_lock: u32 = 0xff7f;

pub fn keymap(arena: Allocator, mapping: Mapping) Allocator.Error!Keymap {
    const per: usize = mapping.per;
    const count = if (per == 0) 0 else mapping.keysyms.len / per;
    const keys = try arena.alloc(keymaps.Key, @as(usize, mapping.first) + count);
    @memset(keys, .{});
    var two = false;
    for (0..count) |index| two = two or differs(levelsOf(mapping.keysyms[index * per ..][0..per]));
    for (0..count) |index| {
        keys[mapping.first + index] = try key(arena, levelsOf(mapping.keysyms[index * per ..][0..per]), two);
    }
    const level3 = modifierOf(mapping, keys, level_three);
    const numlock = modifierOf(mapping, keys, num_lock);
    return .{ .keys = keys, .types = try types(arena, level3, numlock) };
}

/// The two groups of a key's keysyms (`G1L1 G1L2 G2L1 G2L2 G1L3 G1L4 G2L3 G2L4`), by level.
fn levelsOf(syms: []const u32) [2][4]u32 {
    var levels: [2][4]u32 = @splat(@splat(keysym.no_symbol));
    const at = [2][4]usize{ .{ 0, 1, 4, 5 }, .{ 2, 3, 6, 7 } };
    for (at, &levels) |places, *group| {
        for (places, group) |place, *sym| {
            if (place < syms.len) sym.* = syms[place];
        }
    }
    return levels;
}

/// The second group is not the first one written again, as XKB writes a layout of one group.
fn differs(levels: [2][4]u32) bool {
    return !std.mem.eql(u32, levels[1][0..2], levels[0][0..2]) or levels[1][2] != 0 or levels[1][3] != 0;
}

/// A key of `levels`, with its second group when the layout has two (`two`, some key's differs) and it has any keysym.
fn key(arena: Allocator, levels: [2][4]u32, two: bool) Allocator.Error!keymaps.Key {
    const second = two and trimmed(&levels[1]).len > 0;
    const groups = try arena.alloc(keymaps.Group, if (second) 2 else 1);
    for (groups, levels[0..groups.len]) |*group, written| {
        const used = trimmed(&written);
        group.* = .{ .type = typeOf(used), .syms = try arena.dupe(u32, used) };
    }
    const repeats = !keysym.isModifier(levels[0][0]) and levels[0][0] != keysym.no_symbol;
    return .{ .groups = groups, .repeats = repeats };
}

/// The levels with no keysym at the end left out.
fn trimmed(levels: *const [4]u32) []const u32 {
    var length: usize = levels.len;
    while (length > 0 and levels[length - 1] == keysym.no_symbol) length -= 1;
    return levels[0..length];
}

/// The types of `types`, by the name libxkbcommon picks.
const names = [_][]const u8{
    "ONE_LEVEL",  "TWO_LEVEL",             "ALPHABETIC",                "KEYPAD",
    "FOUR_LEVEL", "FOUR_LEVEL_ALPHABETIC", "FOUR_LEVEL_SEMIALPHABETIC", "FOUR_LEVEL_KEYPAD",
};

fn typeOf(syms: []const u32) u16 {
    const compile = @import("infrastructure/ui/platform/xkb/compile.zig");
    const name = compile.automatic(syms);
    for (names, 0..) |known, index| {
        if (std.mem.eql(u8, known, name)) return @intCast(index);
    }
    return 0;
}

/// The real modifiers bound to a key whose first level is `sym`.
fn modifierOf(mapping: Mapping, keys: []const keymaps.Key, sym: u32) u32 {
    var mask: u32 = 0;
    const per: usize = mapping.per_modifier;
    for (0..8) |modifier| {
        const end = @min((modifier + 1) * per, mapping.modifiers.len);
        for (mapping.modifiers[@min(modifier * per, end)..end]) |code| {
            if (code >= keys.len or keys[code].groups.len == 0) continue;
            const first = keys[code].groups[0].syms;
            if (first.len > 0 and first[0] == sym) mask |= @as(u32, 1) << @intCast(modifier);
        }
    }
    return mask;
}

/// The types of `names`, as XKB's `complete` has them, with the level three on `level3` and the keypad on `numlock`;
/// an entry of a modifier no key gives is left out.
fn types(arena: Allocator, level3: u32, numlock: u32) Allocator.Error![]const keymaps.Type {
    const shift = keymaps.bit(.shift);
    const lock = keymaps.bit(.lock);
    const keypad = try entries(arena, &.{.{ .mods = numlock, .level = 1 }}, numlock);
    const made = [_]keymaps.Type{
        .{ .name = names[0] },
        .{ .name = names[1], .mods = shift, .entries = try arena.dupe(Entry, &.{.{ .mods = shift, .level = 1 }}) },
        .{
            .name = names[2],
            .mods = shift | lock,
            .entries = try arena.dupe(Entry, &.{ .{ .mods = shift, .level = 1 }, .{ .mods = lock, .level = 1 } }),
        },
        .{ .name = names[3], .mods = shift | numlock, .entries = keypad },
        .{ .name = names[4], .mods = shift | level3, .entries = try entries(arena, &.{
            .{ .mods = shift, .level = 1 },
            .{ .mods = level3, .level = 2 },
            .{ .mods = shift | level3, .level = 3 },
        }, level3) },
        .{ .name = names[5], .mods = shift | lock | level3, .entries = try entries(arena, &.{
            .{ .mods = shift, .level = 1 },
            .{ .mods = lock, .level = 1 },
            .{ .mods = level3, .level = 2 },
            .{ .mods = shift | level3, .level = 3 },
            .{ .mods = lock | level3, .level = 3 },
            .{ .mods = shift | lock | level3, .level = 2 },
        }, level3) },
        .{ .name = names[6], .mods = shift | lock | level3, .entries = try entries(arena, &.{
            .{ .mods = shift, .level = 1 },
            .{ .mods = lock, .level = 1 },
            .{ .mods = level3, .level = 2 },
            .{ .mods = shift | level3, .level = 3 },
            .{ .mods = lock | level3, .level = 2, .preserve = lock },
            .{ .mods = shift | lock | level3, .level = 3, .preserve = lock },
        }, level3) },
        .{ .name = names[7], .mods = shift | numlock, .entries = keypad },
    };
    return arena.dupe(keymaps.Type, &made);
}

/// All of `all` when some key gives the modifier `wanted`; without it, only the ones of Shift and Lock (the second
/// level).
fn entries(arena: Allocator, all: []const Entry, wanted: u32) Allocator.Error![]const Entry {
    if (wanted != 0) return arena.dupe(Entry, all);
    var kept: std.ArrayList(Entry) = .empty;
    for (all) |entry| {
        if (entry.level == 1 and entry.mods != 0) try kept.append(arena, entry);
    }
    return kept.items;
}
