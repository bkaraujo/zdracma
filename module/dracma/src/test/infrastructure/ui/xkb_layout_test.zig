const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const layouts = @import("infrastructure/ui/platform/xkb/layout.zig");
const Files = @import("xkb_compose_test.zig").Files;

const keymap_text =
    \\xkb_keycodes { <AC01> = 38; <AC11> = 48; };
    \\xkb_types {
    \\    type "ALPHABETIC" { modifiers= Shift+Lock; map[Shift]= 2; map[Lock]= 2; };
    \\    type "TWO_LEVEL" { modifiers= Shift; map[Shift]= 2; };
    \\};
    \\xkb_symbols { key <AC01> { [ a, A ] }; key <AC11> { [ dead_tilde, dead_circumflex ] }; };
;

const files = [_][2][]const u8{
    .{ "/loc/compose.dir", "pt/Compose: pt_BR.UTF-8\n" },
    .{ "/loc/pt/Compose", "<dead_tilde> <a> : \"ã\"\n<dead_circumflex> <a> : \"a very long text indeed\"\n" },
    .{ "/home/me/.XCompose", "<dead_tilde> <A> : \"Ã\"\n" },
};

fn translated(map: keyboard.Keymap, code: u32) keyboard.Translated {
    return map.keyFn(map.context, code);
}

test "the compositor's keymap and the Compose table of the locale" {
    var reading: Files = .{ .entries = &files };
    const settings: layouts.Settings = .{ .locale_dir = "/loc", .locales = &.{ "xx_XX.UTF-8", "pt_BR.UTF-8" } };
    var layout: layouts.Layout = try .init(gpa, reading.reader(), settings);
    defer layout.deinit();
    const map = layout.keymap();
    // Before a keymap: nothing.
    try equal(@as(u32, 0), translated(map, 30).sym);
    try expect(!map.modifiersFn(map.context, .{ 1, 0, 0, 0 }).shift);
    try expect(!layout.loadText("not a keymap {"));
    try expect(layout.loadText(keymap_text));
    // Pressed, latched and locked modifiers are in effect together.
    try expect(map.modifiersFn(map.context, .{ 0, 0, 1, 0 }).shift);
    const upper = translated(map, 30);
    try equal(@as(u32, 'A'), upper.sym);
    try expect(upper.repeats);
    _ = map.modifiersFn(map.context, .{ 0, 0, 0, 0 });
    const compose = map.composeFn.?;
    try equalStrings("", compose(map.context, translated(map, 40)).text.slice());
    try equalStrings("ã", compose(map.context, translated(map, 30)).text.slice());
    try equalStrings("a", compose(map.context, translated(map, 30)).text.slice());
    // A text longer than a key's is not typed.
    _ = map.modifiersFn(map.context, .{ 1, 0, 0, 0 });
    try equalStrings("", compose(map.context, translated(map, 40)).text.slice());
    _ = map.modifiersFn(map.context, .{ 0, 0, 0, 0 });
    try equalStrings("", compose(map.context, translated(map, 30)).text.slice());
    // A key that fits no sequence begun types as it is.
    _ = compose(map.context, translated(map, 40));
    _ = map.modifiersFn(map.context, .{ 1, 0, 0, 0 });
    try equalStrings("A", compose(map.context, translated(map, 30)).text.slice());
}

test "the X server's tables, and a keymap that finds no memory" {
    var reading: Files = .{ .entries = &files };
    var layout: layouts.Layout = try .init(gpa, reading.reader(), .{});
    defer layout.deinit();
    const x11 = layout.x11();

    const core = @import("infrastructure/ui/platform/xkb/core.zig");
    const tables: core.Mapping = .{ .first = 38, .per = 2, .keysyms = &.{ 'q', 'Q' }, .per_modifier = 0, .modifiers = &.{} };
    try expect(x11.mappingFn(x11.keymap.context, tables));
    try equal(@as(u32, 'q'), translated(x11.keymap, 30).sym);
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    layout.gpa = failing.allocator();
    try expect(!layout.loadMapping(tables));
    try expect(!layout.loadText(keymap_text));
    try equal(@as(u32, 'q'), translated(x11.keymap, 30).sym);
    layout.gpa = gpa;
}

test "the Compose table: the user's file first, the locale's when it has none" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var reading: Files = .{ .entries = &files };
    const reader = reading.reader();
    const user = try layouts.composeTable(a, reader, .{ .home = "/home/me", .locale_dir = "/loc", .locales = &.{"pt_BR.UTF-8"} });
    try equal(@as(usize, 1), user.sequences.len);
    try equal(@as(u32, 'A'), user.sequences[0].keys[1]);
    const fallback = try layouts.composeTable(a, reader, .{ .file = "/missing", .locale_dir = "/loc", .locales = &.{"pt_BR.UTF-8"} });
    try equal(@as(usize, 2), fallback.sequences.len);
    // The system's directory by default, which these files do not have.
    try equal(@as(usize, 0), (try layouts.composeTable(a, reader, .{})).sequences.len);
}

test "a key code past any keyboard gives nothing" {
    var reading: Files = .{ .entries = &files };
    var layout: layouts.Layout = try .init(gpa, reading.reader(), .{});
    defer layout.deinit();
    try expect(layout.loadText(keymap_text));
    try equal(@as(u32, 0), translated(layout.keymap(), std.math.maxInt(u32)).sym);
}
