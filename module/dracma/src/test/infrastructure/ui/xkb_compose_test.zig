const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");
const compose = @import("infrastructure/ui/platform/xkb/compose.zig");

/// Files by path, for the reader of the tables.
pub const Files = struct {
    entries: []const [2][]const u8,

    pub fn reader(self: *Files) xcursor.Reader {
        return .{ .context = self, .readFn = read };
    }

    fn read(context: *anyopaque, a: std.mem.Allocator, path: []const u8) ?[]u8 {
        const self: *Files = @ptrCast(@alignCast(context));
        for (self.entries) |entry| {
            if (std.mem.eql(u8, entry[0], path)) return a.dupe(u8, entry[1]) catch null;
        }
        return null;
    }
};

const dead_tilde = 0xfe53;
const dead_acute = 0xfe51;
const multi = 0xff20;

const system_file =
    \\# The locale's file.
    \\<dead_tilde> <a>    : "ã"  atilde # LATIN SMALL LETTER A WITH TILDE
    \\<dead_acute> <a>    : "á"  aacute
    \\<dead_acute> <a>    : "à"  agrave
    \\<Multi_key> <o> <c> : "\xc2\xa9"
    \\<Multi_key> <o>     : "o"
    \\<Multi_key> <q> : "\"\\\n\101\x42\X43\z"
    \\<Multi_key> <e> : "\x4"
    \\<Multi_key> <unknown_key> <a> : "x"
    \\!Ctrl <a> : "y"
    \\<a <b> : "y"
    \\<Multi_key> <b>
    \\<Multi_key> <g
    \\<Multi_key> <h> x
    \\<Multi_key> <c> : no quote
    \\<Multi_key> <d> : "unclosed
    \\<Multi_key> <f> : ""
    \\<a> <a> <a> <a> <a> <a> <a> <a> <a> : "too long"
    \\
;

fn load(arena: std.mem.Allocator, files: *Files, places: compose.Places, path: []const u8) !compose.Table {
    return compose.Table.load(arena, files.reader(), places, path);
}

test "the sequences of a file: the last of one written twice, the longer of two that begin alike" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var files: Files = .{ .entries = &.{.{ "/locale/pt/Compose", system_file }} };
    const table = try load(arena.allocator(), &files, .{ .system = "/locale" }, "/locale/pt/Compose");
    try equal(@as(usize, 5), table.sequences.len);
    var state: compose.State = .{ .table = table };
    try equal(compose.Status.composing, state.feed(dead_tilde));
    // Shift between the keys is let through.
    try equal(compose.Status.nothing, state.feed(0xffe1));
    try equal(compose.Status.nothing, state.feed(0));
    try equalStrings("ã", state.feed('a').composed);
    try equalStrings("à", (try feedAll(&state, &.{ dead_acute, 'a' })).composed);
    try equalStrings("©", (try feedAll(&state, &.{ multi, 'o', 'c' })).composed);
    try equalStrings("\"\\\nAB\x43z", (try feedAll(&state, &.{ multi, 'q' })).composed);
    try equalStrings("\x04", (try feedAll(&state, &.{ multi, 'e' })).composed);
    // A key that fits no sequence begun cancels it; one alone is nothing.
    try equal(compose.Status.cancelled, try feedAll(&state, &.{ dead_tilde, 'z' }));
    try equal(compose.Status.nothing, state.feed('z'));
    try equal(compose.Status.nothing, state.feed(0xffff));
}

fn feedAll(state: *compose.State, keys: []const u32) !compose.Status {
    var status: compose.Status = .nothing;
    for (keys) |key| status = state.feed(key);
    return status;
}

test "includes: the locale's file, the home, the system's directory, and their limits" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var files: Files = .{ .entries = &.{
        .{ "/home/me/.XCompose", "include \"%L\"\ninclude \"%H/more\"\ninclude \"%S/extra\"\ninclude \"100%%\"\ninclude bad\n<a> <b> : \"c\"\n" },
        .{ "/locale/pt/Compose", "<dead_tilde> <a> : \"ã\"\n" },
        .{ "/home/me/more", "<a> <c> : \"d\"\n" },
        .{ "/locale/extra", "<a> <d> : \"e\"\n" },
        .{ "/loop", "include \"/loop\"\n<x> <y> : \"z\"\n" },
        .{ "/odd", "include \"%Q%\"\n" },
    } };
    const places: compose.Places = .{ .system = "/locale", .home = "/home/me", .locale = "pt/Compose" };
    const table = try load(arena.allocator(), &files, places, "/home/me/.XCompose");
    try equal(@as(usize, 4), table.sequences.len);
    // An include of itself stops at the depth's limit; its sequence is read once.
    try equal(@as(usize, 1), (try load(arena.allocator(), &files, places, "/loop")).sequences.len);
    // With no locale nor home, the `%L` and `%H` includes are skipped.
    try equal(@as(usize, 2), (try load(arena.allocator(), &files, .{ .system = "/locale" }, "/home/me/.XCompose")).sequences.len);
    try equal(@as(usize, 0), (try load(arena.allocator(), &files, places, "/odd")).sequences.len);
    try equal(@as(usize, 0), (try load(arena.allocator(), &files, places, "/none")).sequences.len);
}

test "the locale's file in compose.dir" {
    const dir =
        \\# comment
        \\
        \\no colon here
        \\en_US.UTF-8/Compose:    en_US.UTF-8
        \\en_US.UTF-8/Compose:   pt_BR.UTF-8
    ;
    try equalStrings("en_US.UTF-8/Compose", compose.localeFile(dir, "pt_BR.UTF-8").?);
    try equal(@as(?[]const u8, null), compose.localeFile(dir, "ja_JP.UTF-8"));
}
