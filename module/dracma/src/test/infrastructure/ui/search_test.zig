//! The search of the screens (`Context.matches`): case and accents of Latin-1 ignored, any other character as it is,
//! and a name that is not valid UTF-8 read byte by byte.
const std = @import("std");
const expect = std.testing.expect;

fn finds(search: []const u8, text: []const u8) bool {
    const contexts = @import("infrastructure/ui/screens/context.zig");
    const context: contexts.Context = .{
        .book = undefined,
        .scratch = std.testing.allocator,
        .period = undefined,
        .today = undefined,
        .search = search,
    };
    return context.matches(text);
}

test "the search ignores case and the accents of Latin-1" {
    try expect(finds("", "Pensão"));
    try expect(finds("pensao", "Pensão"));
    try expect(finds("PENSÃO", "pensao"));
    try expect(finds("espana", "ESPAÑA"));
    try expect(finds("yr", "Ýr"));
    try expect(finds("ry", "rÿ"));
    try expect(!finds("pensoes", "Pensão"));
}

test "a character out of the letters of Latin-1 is only itself" {
    try expect(finds("€", "10 €"));
    try expect(finds("×", "2 × 3"));
    try expect(!finds("ł", "Łódź"));
}

test "a name that is not valid UTF-8 is read a byte at a time" {
    // A byte that starts no character, one cut short at the end, one whose next byte does not continue it.
    try expect(finds("x", "\xffx"));
    try expect(!finds("z", "x\xc3"));
    try expect(finds("(", "\xc3("));
}
