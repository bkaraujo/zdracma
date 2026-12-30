//! The keymap the Wayland compositor sends (`wl_keyboard.keymap`, format `xkb_v1`): XKB's text, as libxkbcommon
//! writes it, read into a `Keymap`. Read: the key codes and their aliases, the types (`map`, `preserve`), the virtual
//! modifiers, the `interpret`s of the compatibility (the virtual modifier and the repetition they give a key), and the
//! symbols (`[ ... ]` and `symbols[GroupN]`, `type`, `repeat`, `vmods`, `modifier_map`). The actions, the indicators
//! and the geometry are skipped: the compositor keeps the state and says the modifiers.
//! A key with no `type` gets the one libxkbcommon picks by its keysyms (`ONE_LEVEL` to `FOUR_LEVEL_KEYPAD`).
// file_length: 700
const std = @import("std");
const Allocator = std.mem.Allocator;

const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const Keymap = keymaps.Keymap;
const keysym = @import("infrastructure/ui/platform/xkb/keysym.zig");
const lexers = @import("infrastructure/ui/platform/xkb/lexer.zig");
const Lexer = lexers.Lexer;
const Token = lexers.Token;

/// `Syntax`: the text is not XKB's, or goes past a limit of this reader.
pub const Error = error{Syntax} || Allocator.Error;

const definitions = @import("infrastructure/ui/platform/xkb/definitions.zig");
const max_groups = definitions.max_groups;
const Match = definitions.Match;
const Interpret = definitions.Interpret;
const KeyDef = definitions.Key;
const TypeDef = definitions.Type;

/// The sections of a keymap; `other` is one not read, whose statements are skipped.
const Section = enum { keycodes, types, compat, symbols, other };

// fields: 12
const Parser = struct {
    arena: Allocator,
    lexer: Lexer,
    codes: std.StringHashMapUnmanaged(u32) = .empty,
    aliases: std.ArrayList([2][]const u8) = .empty,
    vmods: std.ArrayList([]const u8) = .empty,
    /// The real modifiers a virtual one was declared with (`NumLock= Mod2`), by its index.
    declared: std.ArrayList(u32) = .empty,
    types: std.ArrayList(TypeDef) = .empty,
    interprets: std.ArrayList(Interpret) = .empty,
    level_one: bool = false,
    repeat: bool = false,
    keys: std.ArrayList(KeyDef) = .empty,
    bound: std.ArrayList(definitions.Bound) = .empty,
};

/// The keymap of `text`, all of it in `arena`; `error.Syntax` when the text is not XKB's.
pub fn parse(arena: Allocator, text: []const u8) Error!Keymap {
    var p: Parser = .{ .arena = arena, .lexer = .{ .text = text } };
    try keymapFile(&p);
    for (p.aliases.items) |alias| {
        if (p.codes.get(alias[1])) |code| try p.codes.put(arena, alias[0], code);
    }
    const compile = @import("infrastructure/ui/platform/xkb/compile.zig");
    return compile.keymap(arena, &.{
        .codes = p.codes,
        .vmods = p.declared.items,
        .types = p.types.items,
        .interprets = p.interprets.items,
        .keys = p.keys.items,
        .bound = p.bound.items,
    });
}

/// `xkb_keymap { <sections> };`, or the sections alone.
fn keymapFile(p: *Parser) Error!void {
    if (p.lexer.peek().isWord("xkb_keymap")) {
        _ = p.lexer.next();
        try open(p);
        try sections(p);
        if (!p.lexer.take("}")) return error.Syntax;
        _ = p.lexer.take(";");
        return;
    }
    try sections(p);
    if (p.lexer.peek().kind != .end) return error.Syntax;
}

fn sections(p: *Parser) Error!void {
    while (p.lexer.peek().kind == .word) try section(p);
}

/// The words and the name before a block, and its `{`.
fn open(p: *Parser) Error!void {
    while (true) {
        const token = p.lexer.next();
        if (token.is("{")) return;
        if (token.kind != .word and token.kind != .string) return error.Syntax;
    }
}

fn section(p: *Parser) Error!void {
    const kind = sectionOf(p.lexer.next().text);
    try open(p);
    while (!closing(p)) {
        switch (kind) {
            .keycodes => try keycode(p),
            .types => try typeStatement(p),
            .compat => try compatStatement(p),
            .symbols => try symbolStatement(p),
            .other => skip(p),
        }
    }
    try close(p);
}

fn sectionOf(name: []const u8) Section {
    // The words that open each section, in any case; the compatibility goes by three.
    const names = [_]struct { []const u8, Section }{
        .{ "xkb_keycodes", .keycodes },
        .{ "xkb_types", .types },
        .{ "xkb_compatibility", .compat },
        .{ "xkb_compat", .compat },
        .{ "xkb_compatibility_map", .compat },
        .{ "xkb_symbols", .symbols },
    };
    for (names) |entry| {
        if (std.ascii.eqlIgnoreCase(name, entry[0])) return entry[1];
    }
    return .other;
}

/// The block's `}` is next; the end of the text before it is an error.
fn closing(p: *Parser) bool {
    const token = p.lexer.peek();
    return token.is("}") or token.kind == .end;
}

/// `};` of a block.
fn close(p: *Parser) Error!void {
    if (!p.lexer.take("}")) return error.Syntax;
    _ = p.lexer.take(";");
}

/// A statement not read: to its `;`, or to the `}` that closes the block (left for it).
fn skip(p: *Parser) void {
    var depth: usize = 0;
    while (true) {
        const token = p.lexer.peek();
        if (token.kind == .end) return;
        if (depth == 0 and token.is("}")) return;
        _ = p.lexer.next();
        if (depth == 0 and token.is(";")) return;
        if (token.is("{") or token.is("[") or token.is("(")) depth += 1;
        if (token.is("}") or token.is("]") or token.is(")")) depth -|= 1;
    }
}

/// A value of a key's field not read: to the `,` or the `}` of the key, left for it.
fn skipValue(p: *Parser) void {
    var depth: usize = 0;
    while (true) {
        const token = p.lexer.peek();
        if (token.kind == .end) return;
        if (depth == 0 and (token.is("}") or token.is(","))) return;
        _ = p.lexer.next();
        if (token.is("{") or token.is("[") or token.is("(")) depth += 1;
        if (token.is("}") or token.is("]") or token.is(")")) depth -|= 1;
    }
}

fn expect(p: *Parser, sign: []const u8) Error!void {
    if (!p.lexer.take(sign)) return error.Syntax;
}

fn word(p: *Parser) Error![]const u8 {
    const token = p.lexer.next();
    if (token.kind != .word) return error.Syntax;
    return token.text;
}

fn keyName(p: *Parser) Error![]const u8 {
    const token = p.lexer.next();
    if (token.kind != .key) return error.Syntax;
    return token.text;
}

/// No keyboard has a key code past it; the table of the keys goes up to the greatest one.
const max_code = 0xffff;
/// An index of a type fits in the keys (`keymap.Group`).
const max_types = 0xffff;

/// `<NAME> = 38;` and `alias <A> = <B>;`; the rest (`minimum`, `indicator`) is skipped.
fn keycode(p: *Parser) Error!void {
    const token = p.lexer.peek();
    if (token.kind == .key) {
        const name = try keyName(p);
        try expect(p, "=");
        const code = std.fmt.parseInt(u32, try word(p), 0) catch return error.Syntax;
        if (code > max_code) return error.Syntax;
        try p.codes.put(p.arena, name, code);
        return expect(p, ";");
    }
    if (token.isWord("alias")) {
        _ = p.lexer.next();
        const alias = try keyName(p);
        try expect(p, "=");
        try p.aliases.append(p.arena, .{ alias, try keyName(p) });
        return expect(p, ";");
    }
    skip(p);
}

/// `virtual_modifiers NumLock,Alt,LevelThree;`, each maybe with its real modifiers (`= Mod2`).
fn virtualModifiers(p: *Parser) Error!void {
    _ = p.lexer.next();
    while (true) {
        const name = try word(p);
        const index = try virtualIndex(p, name);
        if (p.lexer.take("=")) p.declared.items[index] = try mods(p) & keymaps.real_mask;
        if (p.lexer.take(";")) return;
        try expect(p, ",");
    }
}

/// The index of the virtual modifier `name` past the real ones, declared on its first use.
fn virtualIndex(p: *Parser, name: []const u8) Error!usize {
    for (p.vmods.items, 0..) |known, index| {
        if (std.mem.eql(u8, known, name)) return index;
    }
    if (p.vmods.items.len >= 32 - keymaps.first_virtual) return error.Syntax;
    try p.vmods.append(p.arena, name);
    try p.declared.append(p.arena, 0);
    return p.vmods.items.len - 1;
}

/// A mask of modifiers: `Shift+Lock+LevelThree`, `none`, `all`.
fn mods(p: *Parser) Error!u32 {
    var mask: u32 = 0;
    while (true) {
        mask |= try modifier(p, try word(p));
        if (!p.lexer.take("+")) return mask;
    }
}

fn modifier(p: *Parser, name: []const u8) Error!u32 {
    if (std.ascii.eqlIgnoreCase(name, "none")) return 0;
    if (std.ascii.eqlIgnoreCase(name, "all")) return keymaps.real_mask;
    if (realOf(name)) |real| return keymaps.bit(real);
    const index = try virtualIndex(p, name);
    return @as(u32, 1) << @intCast(keymaps.first_virtual + index);
}

fn realOf(name: []const u8) ?keymaps.Real {
    // The names of the real modifiers, in any case; `ctrl` is Control too.
    const names = [_]struct { []const u8, keymaps.Real }{
        .{ "shift", .shift }, .{ "lock", .lock }, .{ "control", .control }, .{ "ctrl", .control },
        .{ "mod1", .mod1 },   .{ "mod2", .mod2 }, .{ "mod3", .mod3 },       .{ "mod4", .mod4 },
        .{ "mod5", .mod5 },
    };
    for (names) |entry| {
        if (std.ascii.eqlIgnoreCase(name, entry[0])) return entry[1];
    }
    return null;
}

/// `Level3` or `3`, from 0.
fn levelOf(p: *Parser) Error!u8 {
    const text = try word(p);
    const digits = if (std.ascii.startsWithIgnoreCase(text, "level")) text[5..] else text;
    const number = std.fmt.parseInt(u8, digits, 10) catch return error.Syntax;
    if (number == 0) return error.Syntax;
    return number - 1;
}

fn typeStatement(p: *Parser) Error!void {
    const token = p.lexer.peek();
    if (token.isWord("virtual_modifiers")) return virtualModifiers(p);
    if (!token.isWord("type")) return skip(p);
    _ = p.lexer.next();
    const name = p.lexer.next();
    if (name.kind != .string or p.types.items.len >= max_types) return error.Syntax;
    try expect(p, "{");
    var kind: TypeDef = .{ .name = name.text };
    while (!closing(p)) try typeField(p, &kind);
    try close(p);
    try p.types.append(p.arena, kind);
}

/// `modifiers= Shift;`, `map[Shift]= Level2;`, `preserve[Lock+LevelThree]= Lock;`; the rest is skipped.
fn typeField(p: *Parser, kind: *TypeDef) Error!void {
    const field = p.lexer.peek();
    if (field.isWord("modifiers")) {
        _ = p.lexer.next();
        try expect(p, "=");
        kind.mods = try mods(p);
        return expect(p, ";");
    }
    const is_map = field.isWord("map");
    if (!is_map and !field.isWord("preserve")) return skip(p);
    _ = p.lexer.next();
    try expect(p, "[");
    const mask = try mods(p);
    try expect(p, "]");
    try expect(p, "=");
    const entry = try entryOf(p, kind, mask);
    if (is_map) entry.level = try levelOf(p) else entry.preserve = try mods(p);
    return expect(p, ";");
}

/// The entry of `mask` in the type, made on its first `map` or `preserve`.
fn entryOf(p: *Parser, kind: *TypeDef, mask: u32) Error!*keymaps.Entry {
    for (kind.entries.items) |*entry| {
        if (entry.mods == mask) return entry;
    }
    try kind.entries.append(p.arena, .{ .mods = mask, .level = 0 });
    return &kind.entries.items[kind.entries.items.len - 1];
}

fn compatStatement(p: *Parser) Error!void {
    const token = p.lexer.peek();
    if (token.isWord("virtual_modifiers")) return virtualModifiers(p);
    if (!token.isWord("interpret")) return skip(p);
    _ = p.lexer.next();
    if (p.lexer.take(".")) return interpretDefault(p);
    try interpret(p);
}

/// `interpret.repeat= False;` and `interpret.useModMapMods= AnyLevel;`: the defaults of the `interpret`s after.
fn interpretDefault(p: *Parser) Error!void {
    const field = try word(p);
    try expect(p, "=");
    const value = try word(p);
    if (std.ascii.eqlIgnoreCase(field, "repeat")) p.repeat = boolOf(value) orelse false;
    if (std.ascii.eqlIgnoreCase(field, "usemodmapmods")) p.level_one = isLevelOne(value);
    try expect(p, ";");
}

/// `interpret <keysym>+<match>(<mods>) { ... };`, where `Any` is any keysym and the match is optional.
fn interpret(p: *Parser) Error!void {
    const name = try word(p);
    const any = std.ascii.eqlIgnoreCase(name, "any");
    const sym = keysym.fromName(name);
    var made: Interpret = .{ .sym = if (any) null else sym, .level_one = p.level_one, .repeat = p.repeat };
    if (p.lexer.take("+")) try condition(p, &made);
    try expect(p, "{");
    while (!closing(p)) try interpretField(p, &made);
    try close(p);
    // A keysym not known matches nothing.
    if (any or sym != null) try p.interprets.append(p.arena, made);
}

/// `AnyOf(Shift+Lock)`, or a mask alone (matched exactly).
fn condition(p: *Parser, made: *Interpret) Error!void {
    const name = try word(p);
    // The words of a match, in any case; any other word is a modifier.
    const matches = [_]struct { []const u8, Match }{
        .{ "exactly", .exactly },            .{ "allof", .all_of }, .{ "noneof", .none_of }, .{ "anyof", .any_of },
        .{ "anyofornone", .any_of_or_none },
    };
    for (matches) |entry| {
        if (!std.ascii.eqlIgnoreCase(name, entry[0])) continue;
        made.match = entry[1];
        try expect(p, "(");
        made.mods = try mods(p) & keymaps.real_mask;
        return expect(p, ")");
    }
    made.match = .exactly;
    var mask = try modifier(p, name);
    if (p.lexer.take("+")) mask |= try mods(p);
    made.mods = mask & keymaps.real_mask;
}

/// `virtualModifier= Alt;`, `useModMapMods= level1;`, `repeat= True;`; the rest (the action) is skipped.
fn interpretField(p: *Parser, made: *Interpret) Error!void {
    const field = p.lexer.peek();
    const known = field.isWord("virtualmodifier") or field.isWord("virtualmod") or field.isWord("usemodmapmods") or
        field.isWord("usemodmap") or field.isWord("repeat");
    if (!known) return skip(p);
    _ = p.lexer.next();
    try expect(p, "=");
    const value = try word(p);
    if (field.isWord("repeat")) {
        made.repeat = boolOf(value) orelse made.repeat;
    } else if (field.isWord("usemodmapmods") or field.isWord("usemodmap")) {
        made.level_one = isLevelOne(value);
    } else {
        made.virtual = @intCast(try virtualIndex(p, value));
    }
    try expect(p, ";");
}

fn boolOf(value: []const u8) ?bool {
    for ([_][]const u8{ "true", "yes", "on" }) |yes| {
        if (std.ascii.eqlIgnoreCase(value, yes)) return true;
    }
    for ([_][]const u8{ "false", "no", "off" }) |no| {
        if (std.ascii.eqlIgnoreCase(value, no)) return false;
    }
    return null;
}

fn isLevelOne(value: []const u8) bool {
    return std.ascii.eqlIgnoreCase(value, "level1") or std.ascii.eqlIgnoreCase(value, "levelone");
}

fn symbolStatement(p: *Parser) Error!void {
    const token = p.lexer.peek();
    if (token.isWord("key")) {
        _ = p.lexer.next();
        var key: KeyDef = .{ .name = try keyName(p) };
        try expect(p, "{");
        var next_group: usize = 0;
        while (!closing(p)) {
            try keyField(p, &key, &next_group);
            if (!p.lexer.take(",")) break;
        }
        try close(p);
        return p.keys.append(p.arena, key);
    }
    if (token.isWord("modifier_map") or token.isWord("modmap") or token.isWord("mod_map")) return modifierMap(p);
    skip(p);
}

/// `[ a, A ]` (the next group), or `<field>[GroupN]= <value>`.
fn keyField(p: *Parser, key: *KeyDef, next_group: *usize) Error!void {
    if (p.lexer.peek().is("[")) {
        if (next_group.* < max_groups) key.groups[next_group.*].syms = try symbols(p) else _ = try symbols(p);
        next_group.* += 1;
        return;
    }
    const field = try word(p);
    const group = try groupIndex(p);
    try expect(p, "=");
    if (std.ascii.eqlIgnoreCase(field, "type")) return keyType(p, key, group);
    if (std.ascii.eqlIgnoreCase(field, "symbols")) {
        const syms = try symbols(p);
        const index = group orelse 0;
        if (index < max_groups) key.groups[index].syms = syms;
        return;
    }
    if (std.ascii.eqlIgnoreCase(field, "repeat") or std.ascii.eqlIgnoreCase(field, "repeats")) {
        key.repeat = boolOf(try word(p));
        return;
    }
    if (std.ascii.eqlIgnoreCase(field, "vmods") or std.ascii.eqlIgnoreCase(field, "virtualmods")) {
        key.vmods = try mods(p);
        return;
    }
    skipValue(p);
}

/// `[Group2]` or `[2]` after a field, from 0; null without it.
fn groupIndex(p: *Parser) Error!?usize {
    if (!p.lexer.take("[")) return null;
    const text = try word(p);
    try expect(p, "]");
    const digits = if (std.ascii.startsWithIgnoreCase(text, "group")) text[5..] else text;
    const number = std.fmt.parseInt(usize, digits, 10) catch return error.Syntax;
    if (number == 0) return error.Syntax;
    return number - 1;
}

fn keyType(p: *Parser, key: *KeyDef, group: ?usize) Error!void {
    const name = p.lexer.next();
    if (name.kind != .string) return error.Syntax;
    const index = group orelse {
        key.type = name.text;
        return;
    };
    if (index < max_groups) key.groups[index].type = name.text;
}

/// `[ a, A, { b, c }, 0x1008ff12 ]`: a name not known, and a level of more than one keysym, are no keysym.
fn symbols(p: *Parser) Error![]const u32 {
    try expect(p, "[");
    var list: std.ArrayList(u32) = .empty;
    if (p.lexer.take("]")) return list.items;
    while (true) {
        try list.append(p.arena, try level(p));
        if (p.lexer.take("]")) return list.items;
        try expect(p, ",");
    }
}

fn level(p: *Parser) Error!u32 {
    if (!p.lexer.take("{")) return keysym.fromName(try word(p)) orelse keysym.no_symbol;
    var count: usize = 0;
    var sym: u32 = keysym.no_symbol;
    while (!p.lexer.take("}")) {
        if (count > 0) try expect(p, ",");
        sym = keysym.fromName(try word(p)) orelse keysym.no_symbol;
        count += 1;
    }
    return if (count == 1) sym else keysym.no_symbol;
}

/// `modifier_map Mod1 { <LALT>, Meta_L };`: a modifier that is not real is skipped.
fn modifierMap(p: *Parser) Error!void {
    _ = p.lexer.next();
    const real = realOf(try word(p)) orelse return skip(p);
    try expect(p, "{");
    while (!p.lexer.take("}")) {
        const token = p.lexer.next();
        switch (token.kind) {
            .key => try p.bound.append(p.arena, .{ .real = @backingInt(real), .key = token.text, .sym = 0 }),
            .word => try p.bound.append(p.arena, .{ .real = @backingInt(real), .key = null, .sym = keysym.fromName(token.text) orelse 0 }),
            else => if (!token.is(",")) return error.Syntax,
        }
    }
    try expect(p, ";");
}
