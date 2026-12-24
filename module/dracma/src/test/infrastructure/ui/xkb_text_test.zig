const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const keymaps = @import("infrastructure/ui/platform/xkb/keymap.zig");
const text = @import("infrastructure/ui/platform/xkb/text.zig");

/// The keymap of the Brazilian layout as libxkbcommon 1.6 writes it for the compositor (`xkb_keymap_get_as_string`).
const brazilian = "module/dracma/src/test/fixtures/xkb/br.xkb";

const shift = keymaps.bit(.shift);
const lock = keymaps.bit(.lock);
const mod2 = keymaps.bit(.mod2);
const mod5 = keymaps.bit(.mod5);

fn sym(map: keymaps.Keymap, code: u32, mods: u32) u32 {
    return map.translate(code, .{ .mods = mods }).sym;
}

test "the Brazilian keymap a compositor sends" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const map = try text.parse(a, try std.Io.Dir.cwd().readFileAlloc(std.testing.io, brazilian, a, .limited(1 << 20)));
    try equal(@as(u32, 'a'), sym(map, 38, 0));
    try equal(@as(u32, 'A'), sym(map, 38, lock));
    try equal(@as(u32, 0xe6), sym(map, 38, mod5));
    try equal(@as(u32, 0xe7), sym(map, 47, 0));
    try equal(@as(u32, 0xc7), sym(map, 47, shift));
    try equal(@as(u32, 0xfe51), sym(map, 47, mod5));
    try equalStrings("ç", map.translate(47, .{}).text.slice());
    try equal(@as(u32, 0xff9c), sym(map, 87, 0));
    try equal(@as(u32, 0xffb1), sym(map, 87, mod2));
    try expect(map.repeats(38));
    try expect(!map.repeats(50));
    // AltGr (RALT) binds LevelThree to Mod5; the alias ALGR is the same key.
    try equal(@as(u32, 0xfe03), sym(map, 108, 0));
}

/// Most of what the reader takes, in a few keys.
const small =
    \\xkb_keymap {
    \\xkb_keycodes "test" {
    \\    minimum = 8;
    \\    maximum = 255;
    \\    <A> = 10; <B> = 11; <C> = 12; <D> = 13; <E> = 14; <F> = 15; <G> = 16; <H> = 17; <I> = 18; <J> = 19;
    \\    <K> = 20; <L> = 21; <M> = 22; <N> = 23; <O> = 24; <P> = 25; <Q> = 26; <R> = 27; <S> = 28; <T> = 29;
    \\    alias <AL> = <A>;
    \\    alias <NONE> = <MISSING>;
    \\    indicator 1 = "Caps Lock";
    \\};
    \\// The types, with virtual modifiers declared with and without their real ones.
    \\xkb_types "test" {
    \\    virtual_modifiers NumLock= Mod2, LevelThree, Alt;
    \\    type "ONE_LEVEL" { modifiers= none; level_name[1]= "Any"; };
    \\    type "TWO_LEVEL" { modifiers= Shift; map[Shift]= Level2; };
    \\    type "ALPHABETIC" { modifiers= Shift+Lock; map[Shift]= 2; map[Lock]= 2; };
    \\    type "KEYPAD" { modifiers= Shift+NumLock; map[NumLock]= 2; };
    \\    type "FOUR_LEVEL" { modifiers= Shift+LevelThree; map[Shift]= 2; map[LevelThree]= 3; map[Shift+LevelThree]= 4; };
    \\    type "FOUR_LEVEL_ALPHABETIC" { modifiers= Shift+Lock+LevelThree; map[Shift]= 2; map[Lock]= 2; map[LevelThree]= 3; };
    \\    type "FOUR_LEVEL_SEMIALPHABETIC" {
    \\        modifiers= Shift+Lock+LevelThree;
    \\        map[Shift]= 2; map[Lock]= 2; map[LevelThree]= 3;
    \\        preserve[Lock+LevelThree]= Lock;
    \\        map[Lock+LevelThree]= 3;
    \\    };
    \\    type "FOUR_LEVEL_KEYPAD" { modifiers= Shift+NumLock; map[NumLock]= 2; };
    \\    type "EIGHT_LEVEL" { modifiers= Shift; map[Shift]= 2; };
    \\    type "ALT" { modifiers= Alt+Ctrl; map[Alt]= 2; map[Ctrl]= 2; };
    \\    type "UNUSED" { modifiers= Hyper; map[Hyper]= 2; };
    \\};
    \\xkb_compatibility "test" {
    \\    virtual_modifiers NumLock;
    \\    interpret.useModMapMods= AnyLevel;
    \\    interpret.repeat= False;
    \\    interpret.locking= False;
    \\    indicator "Caps Lock" { modifiers= Lock; };
    \\    interpret Num_Lock+AnyOf(all) { virtualModifier= NumLock; action= LockMods(modifiers=NumLock); };
    \\    interpret ISO_Level3_Shift+AnyOf(all) { virtualModifier= LevelThree; useModMapMods= level1; repeat= maybe; };
    \\    interpret Alt_L+Exactly(Mod1) { virtualModifier= Alt; };
    \\    interpret Super_L+AllOf(Mod4) { repeat= Yes; };
    \\    interpret Hyper_L+NoneOf(Mod4) { repeat= No; };
    \\    interpret Meta_L+Mod1+Shift { repeat= On; };
    \\    interpret Unknown_Sym+AnyOf(all) { repeat= True; };
    \\    interpret KP_1+AnyOfOrNone(all) { repeat= True; };
    \\    interpret Any+AnyOf(all) { action= SetMods(modifiers=modMapMods,clearLocks); };
    \\    interpret.useModMapMods= levelone;
    \\    interpret Caps_Lock { repeat= Off; };
    \\    interpret Mode_switch+AnyOfOrNone(all) { useModMapMods= level1; virtualModifier= Alt; };
    \\    interpret Super_R+Mod4 { };
    \\};
    \\xkb_symbols "test" {
    \\    name[Group1]= "Test";
    \\    key <A> { [ a, A ], [ b, B ] };
    \\    key <B> { type= "ONE_LEVEL", symbols[Group1]= [ 1, exclam ], repeat= No };
    \\    key <C> { [ KP_End, KP_1 ] };
    \\    key <D> { [ Num_Lock ] };
    \\    key <E> { type[Group1]= "ONE_LEVEL", symbols[1]= [ ISO_Level3_Shift ], actions[Group1]= [ SetMods(modifiers=Mod5) ] };
    \\    key <F> { [ q, Q, at, Greek_OMEGA ] };
    \\    key <G> { [ a, A, ae, AE ] };
    \\    key <H> { [ 1, exclam, onesuperior ] };
    \\    key <I> { [ KP_End, KP_1, x, y ] };
    \\    key <J> { [ a, b, c, d, e ] };
    \\    key <K> { [ Alt_L, Meta_L ], vmods= Alt, repeats= Default, overlay1= <A> };
    \\    key <L> { [ { a, b }, { c }, {}, not_a_keysym, 0x61 ] };
    \\    key <M> { [ Super_L ], [ ], [ x ], [ y ], [ z ] };
    \\    key <N> { [ Hyper_L ], symbols[Group5]= [ w ], type[Group6]= "TWO_LEVEL", virtualmods= Alt };
    \\    key <O> { type= "MISSING", [ a ] };
    \\    key <P> { [ Caps_Lock ] };
    \\    key <Q> { [ BackSpace, BackSpace ], repeat= Yes };
    \\    key <R> { [ Meta_L ] };
    \\    key <S> { type[Group2]= "TWO_LEVEL", [ a, Mode_switch ], symbols[Group3]= [ { not_a_keysym } ] };
    \\    key <T> { symbols= [ Super_R ] };
    \\    key <Z> { [ z ] };
    \\    modifier_map Mod2 { <D>, Shift_L };
    \\    modifier_map Mod5 { <E>, Meta_L };
    \\    modifier_map Mod1 { <K>, <R> };
    \\    modifier_map Mod4 { <M>, <N> };
    \\    modifier_map Lock { Caps_Lock, not_a_keysym };
    \\    modifier_map LevelThree { <A> };
    \\};
    \\xkb_geometry "test" { description= "skipped"; shape "x" { { [ 1, 1 ] } }; };
    \\};
;

test "the parts a compositor writes: types, interprets, symbols and their bindings" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const map = try text.parse(arena.allocator(), small);
    // Two groups by order; the alias is the same key.
    try equal(@as(u32, 'b'), map.translate(10, .{ .group = 1 }).sym);
    try equal(@as(u32, '1'), sym(map, 11, shift));
    try expect(!map.repeats(11));
    try equal(@as(u32, 0xffb1), sym(map, 12, mod2));
    try equal(@as(u32, 0xffb1), sym(map, 12, 1 << keymaps.first_virtual));
    // LevelThree stands for Mod5, through the interpret of the key on Mod5.
    try equal(@as(u32, '@'), sym(map, 15, mod5));
    try equal(@as(u32, 0xe6), sym(map, 16, mod5));
    try equal(@as(u32, 0xb9), sym(map, 17, mod5));
    try equal(@as(u32, 0xffb1), sym(map, 18, mod2));
    try equal(@as(u32, 'b'), sym(map, 19, shift));
    try equal(@as(u32, 0), sym(map, 21, 0));
    try equal(@as(u32, 'c'), sym(map, 21, shift));
    try equal(@as(u32, 'a'), map.keys[21].groups[0].syms[4]);
    // Four groups at most; the fifth list is left.
    try equal(@as(usize, 4), map.keys[22].groups.len);
    try equal(@as(usize, 1), map.keys[23].groups.len);
    try equal(@as(u32, 'a'), sym(map, 24, shift));
    try expect(map.repeats(10));
    try expect(!map.repeats(13));
    try expect(!map.repeats(14));
    try expect(map.repeats(25) == false);
    try expect(map.repeats(26));
    try expect(!map.repeats(27));
    try expect(!map.repeats(99));
    // A group with a type and no keysyms, before one that has them; a name not known in braces.
    try equal(@as(usize, 3), map.keys[28].groups.len);
    try equal(@as(usize, 0), map.keys[28].groups[1].syms.len);
    try equal(@as(u32, 0), map.keys[28].groups[2].syms[0]);
    try equal(@as(u32, 0xffec), sym(map, 29, 0));
}

test "what is not XKB's text" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const bad = [_][]const u8{
        "xkb_keymap { xkb_types { };",
        "xkb_types { }; }",
        "xkb_types ; { };",
        "xkb_types {",
        "xkb_keycodes { <A> = x; };",
        "xkb_keycodes { <A> 9; };",
        "xkb_keycodes { <A> = 9 };",
        "xkb_keycodes { alias A = <B>; };",
        "xkb_types { virtual_modifiers A B; };",
        "xkb_types { virtual_modifiers <A>; };",
        "xkb_types { type NAME { }; };",
        "xkb_types { type \"T\" { map[Shift]= LevelX; }; };",
        "xkb_types { type \"T\" { map[Shift]= 0; }; };",
        "xkb_types { type \"T\" { map[Shift]= Level2 }; };",
        "xkb_types { type \"T\" { map[Shift = 2; }; };",
        "xkb_types { type \"T\" { modifiers= Shift }; };",
        "xkb_types { type \"T\" { modifiers= +; }; };",
        "xkb_compat { interpret.repeat True; };",
        "xkb_compat { interpret.repeat= True };",
        "xkb_compat { interpret a+AnyOf(Shift { }; };",
        "xkb_compat { interpret a+AnyOf Shift) { }; };",
        "xkb_compat { interpret a { virtualModifier Alt; }; };",
        "xkb_compat { interpret a { repeat= True }; };",
        "xkb_compat { interpret a; };",
        "xkb_compat { interpret { }; };",
        "xkb_symbols { key A { }; };",
        "xkb_symbols { key <A> [ a ]; };",
        "xkb_symbols { key <A> { [ a b ] }; };",
        "xkb_symbols { key <A> { type= ONE }; };",
        "xkb_symbols { key <A> { type[GroupX]= \"T\" }; };",
        "xkb_symbols { key <A> { type[0]= \"T\" }; };",
        "xkb_symbols { key <A> { type[Group1 = \"T\" }; };",
        "xkb_symbols { key <A> { type \"T\" }; };",
        "xkb_symbols { key <A> { [ { a b } ] }; };",
        "xkb_symbols { key <A> { [ a ] ; };",
        "xkb_symbols { modifier_map Shift { \"x\" }; };",
        "xkb_symbols { modifier_map Shift { <A> } };",
        "xkb_symbols { modifier_map Shift <A>; };",
        "xkb_symbols { modifier_map; };",
        "xkb_symbols { key <A> { = [ a ] }; };",
        "xkb_types { /* never closed",
        "\x00xkb_keycodes { <A = 9; };",
        "xkb_types { type \"T",
        "xkb_keycodes { <A> = 0xffffffff; };",
        "xkb_geometry { ) ] ",
        "xkb_symbols { key <A> { overlay1= ) ] ",
    };
    for (bad) |source| {
        std.testing.expectError(error.Syntax, text.parse(arena.allocator(), source)) catch |err| {
            std.debug.print("not refused: {s}\n", .{source});
            return err;
        };
    }
    var many: std.ArrayList(u8) = .empty;
    try many.appendSlice(arena.allocator(), "xkb_types { virtual_modifiers ");
    for (0..25) |index| try many.print(arena.allocator(), "V{d},", .{index});
    try many.appendSlice(arena.allocator(), "W; };");
    try std.testing.expectError(error.Syntax, text.parse(arena.allocator(), many.items));
}

test "what is skipped, and an unfinished statement at the end of the text" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const skipped = try text.parse(a,
        \\# A comment, and one of a block.
        \\xkb_keycodes { /* nine */ <A> = 9; } ;
        \\xkb_symbols { key <A> { [ a ], actions[Group1]= [ SetMods(modifiers=Shift), { x } ] }; };
        \\xkb_compat { interpret a+AnyOf(all) { action= SetMods(modifiers=(Shift)); }; };
    );
    try equal(@as(u32, 'a'), skipped.translate(9, .{}).sym);
    try std.testing.expectError(error.Syntax, text.parse(a, "xkb_geometry { shape \"x\" { [ 1"));
    try std.testing.expectError(error.Syntax, text.parse(a, "xkb_symbols { key <A> { overlay1= (<B>"));
    try std.testing.expectError(error.Syntax, text.parse(a, "xkb_symbols { name[Group1]= \"x\""));
    _ = try text.parse(a, "xkb_geometry { description= \"x\" };");
    _ = try text.parse(a, "xkb_types { something= 1; }; // the end");
    _ = try text.parse(a, "xkb_compat { interpret.repeat= Maybe; };");
    _ = try text.parse(a, "xkb_symbols { key <A> { }; };");
    const empty = try text.parse(a, "");
    try equal(@as(usize, 1), empty.keys.len);
    _ = try text.parse(a, "xkb_keymap \"named\" { }");
}

test "more types than an index holds are refused" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var many: std.ArrayList(u8) = .empty;
    try many.appendSlice(arena.allocator(), "xkb_types {");
    for (0..0x10000) |_| try many.appendSlice(arena.allocator(), "type \"T\"{};");
    try many.appendSlice(arena.allocator(), "};");
    try std.testing.expectError(error.Syntax, text.parse(arena.allocator(), many.items));
}
