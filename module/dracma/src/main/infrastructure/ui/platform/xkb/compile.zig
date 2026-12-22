//! The definitions read from XKB's text (`text.zig`) made into a `Keymap`, as libxkbcommon compiles them: each key by
//! its code, with a type for each group (the given one, or the automatic one by its keysyms); the `interpret`s bind
//! virtual modifiers and the repetition to the keys; each virtual modifier stands for the real modifiers of the keys
//! bound to it; the types' masks become real modifiers.
const std = @import("std");
const Allocator = std.mem.Allocator;

const definitions = @import("infrastructure/ui/platform/xkb/definitions.zig");
const Interpret = definitions.Interpret;
const Parsed = definitions.Parsed;
const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const Keymap = keymaps.Keymap;
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");

pub fn keymap(arena: Allocator, parsed: *const Parsed) Allocator.Error!Keymap {
    var max: u32 = 0;
    var codes = parsed.codes.valueIterator();
    while (codes.next()) |code| max = @max(max, code.*);
    const defs = try arena.alloc(?*const definitions.Key, max + 1);
    @memset(defs, null);
    for (parsed.keys) |*def| {
        if (parsed.codes.get(def.name)) |code| defs[code] = def;
    }
    const keys = try arena.alloc(keymaps.Key, max + 1);
    for (keys, defs) |*key, def| key.* = if (def) |known| try keyOf(arena, parsed, known) else .{};
    const virtual = try arena.dupe(u32, parsed.vmods);
    sortInterprets(parsed.interprets);
    for (keys, defs, 0..) |*key, def, code| {
        const known = def orelse continue;
        const modmap = bound(parsed, keys, @intCast(code));
        const vmodmap = bind(key, known, parsed.interprets, modmap);
        for (virtual, 0..) |*mapping, index| {
            if (vmodmap & (@as(u32, 1) << @intCast(keymaps.first_virtual + index)) != 0) mapping.* |= modmap;
        }
    }
    var result: Keymap = .{ .keys = keys, .types = &.{}, .virtual = virtual };
    result.types = try typesOf(arena, parsed, &result);
    return result;
}

fn keyOf(arena: Allocator, parsed: *const Parsed, def: *const definitions.Key) Allocator.Error!keymaps.Key {
    var count: usize = 0;
    for (def.groups, 0..) |group, index| {
        if (group.syms != null) count = index + 1;
    }
    const groups = try arena.alloc(keymaps.Group, count);
    for (groups, def.groups[0..count]) |*into, group| {
        const syms = group.syms orelse &.{};
        const name = group.type orelse def.type orelse automatic(syms);
        into.* = .{ .type = typeIndex(parsed, name), .syms = syms };
    }
    return .{ .groups = groups };
}

/// The index of the type `name`; one past the last (no levels) when there is none.
fn typeIndex(parsed: *const Parsed, name: []const u8) u16 {
    for (parsed.types, 0..) |kind, index| {
        if (std.mem.eql(u8, kind.name, name)) return @intCast(index);
    }
    return @intCast(parsed.types.len);
}

/// The type libxkbcommon gives a group with no `type`, by its keysyms: a lower and an upper letter make it
/// alphabetic, a key of the keypad a keypad.
pub fn automatic(syms: []const u32) []const u8 {
    if (syms.len <= 1) return "ONE_LEVEL";
    const letter = keysym.isLower(syms[0]) and keysym.isUpper(syms[1]);
    const keypad = keysym.isKeypad(syms[0]) or keysym.isKeypad(syms[1]);
    if (syms.len == 2) {
        if (letter) return "ALPHABETIC";
        return if (keypad) "KEYPAD" else "TWO_LEVEL";
    }
    if (syms.len > 4) return "EIGHT_LEVEL";
    if (letter) {
        const upper = if (syms.len == 4) syms[3] else keysym.no_symbol;
        if (keysym.isLower(syms[2]) and keysym.isUpper(upper)) return "FOUR_LEVEL_ALPHABETIC";
        return "FOUR_LEVEL_SEMIALPHABETIC";
    }
    return if (keypad) "FOUR_LEVEL_KEYPAD" else "FOUR_LEVEL";
}

/// The real modifiers of `modifier_map` bound to the key of `code`.
fn bound(parsed: *const Parsed, keys: []const keymaps.Key, code: u32) u32 {
    var mask: u32 = 0;
    for (parsed.bound) |entry| {
        const target = if (entry.key) |name| parsed.codes.get(name) else firstWith(keys, entry.sym);
        if (target == code) mask |= @as(u32, 1) << entry.real;
    }
    return mask;
}

/// The first key whose first level is `sym`.
fn firstWith(keys: []const keymaps.Key, sym: u32) ?u32 {
    for (keys, 0..) |key, code| {
        if (key.groups.len == 0 or key.groups[0].syms.len == 0) continue;
        if (key.groups[0].syms[0] == sym) return @intCast(code);
    }
    return null;
}

/// The `interpret`s in the order libxkbcommon tries them: the ones of a keysym before `Any`, each by its match.
fn sortInterprets(interprets: []Interpret) void {
    std.mem.sort(Interpret, interprets, {}, struct {
        fn less(_: void, a: Interpret, b: Interpret) bool {
            if ((a.sym == null) != (b.sym == null)) return a.sym != null;
            return @backingInt(a.match) < @backingInt(b.match);
        }
    }.less);
}

/// The `interpret` of each level sets the key's repetition (the first level's; a key repeats only by it) and the virtual modifiers it is bound
/// to (all levels', or the first's only for `useModMapMods= level1`): what the key's own `repeat` and `vmods` do not.
fn bind(key: *keymaps.Key, def: *const definitions.Key, interprets: []const Interpret, modmap: u32) u32 {
    var vmodmap: u32 = 0;
    for (key.groups, 0..) |group, group_index| {
        for (group.syms, 0..) |sym, level| {
            const found = find(interprets, sym, modmap, level) orelse continue;
            const first = group_index == 0 and level == 0;
            if (first) key.repeats = found.repeat;
            const virtual = found.virtual orelse continue;
            if (first or !found.level_one) vmodmap |= @as(u32, 1) << @intCast(keymaps.first_virtual + @as(u32, virtual));
        }
    }
    if (def.repeat) |repeat| key.repeats = repeat;
    return def.vmods orelse vmodmap;
}

/// libxkbcommon's `interpret` of a keysym no other matches: it repeats.
const default_interpret: Interpret = .{ .sym = null, .level_one = false, .repeat = true };

/// The first `interpret` that matches a level's keysym; none for a level with no keysym.
fn find(interprets: []const Interpret, sym: u32, modmap: u32, level: usize) ?*const Interpret {
    if (sym == keysym.no_symbol) return null;
    for (interprets) |*entry| {
        if (entry.sym) |wanted| {
            if (wanted != sym) continue;
        }
        const mods = if (entry.level_one and level != 0) 0 else modmap;
        if (matches(entry.match, entry.mods, mods)) return entry;
    }
    return &default_interpret;
}

fn matches(match: definitions.Match, wanted: u32, mods: u32) bool {
    return switch (match) {
        .none_of => wanted & mods == 0,
        .any_of_or_none => mods == 0 or wanted & mods != 0,
        .any_of => wanted & mods != 0,
        .all_of => wanted & mods == wanted,
        .exactly => wanted == mods,
    };
}

/// The types with their masks in real modifiers; an entry of virtual modifiers bound to none never applies.
fn typesOf(arena: Allocator, parsed: *const Parsed, compiled: *const Keymap) Allocator.Error![]const keymaps.Type {
    const types = try arena.alloc(keymaps.Type, parsed.types.len);
    for (types, parsed.types) |*into, def| {
        var entries: std.ArrayList(keymaps.Entry) = .empty;
        for (def.entries.items) |entry| {
            const mods = compiled.real(entry.mods);
            if (entry.mods != 0 and mods == 0) continue;
            try entries.append(arena, .{ .mods = mods, .level = entry.level, .preserve = compiled.real(entry.preserve) });
        }
        into.* = .{ .name = def.name, .mods = compiled.real(def.mods), .entries = entries.items };
    }
    return types;
}
