const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const same = std.testing.expectEqualStrings;

const editors = @import("infrastructure/ui/widgets.zig").editor;

test "typing goes in at the caret and over the selection" {
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try expect(try editor.insert("ação"));
    try same("ação", editor.slice());
    try equal(@as(usize, 6), editor.cursor);
    editor.left(false);
    editor.left(true);
    try same("ã", editor.selected());
    try expect(try editor.insert("a"));
    try same("açao", editor.slice());
    try expect(!try editor.insert(""));
    try editor.set("xy");
    try equal([2]usize{ 2, 2 }, editor.selection());
    editor.offset = 9;
    editor.clear();
    try same("", editor.slice());
    try equal([2]usize{ 0, 0 }, editor.selection());
    try equal(@as(i32, 0), editor.offset);
}

test "left and right step by character; with a selection they go to its ends" {
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("éa");
    editor.left(false);
    try equal(@as(usize, 2), editor.cursor);
    editor.left(false);
    try equal(@as(usize, 0), editor.cursor);
    editor.left(false);
    try equal(@as(usize, 0), editor.cursor);
    editor.right(true);
    editor.right(true);
    editor.right(true);
    try same("éa", editor.selected());
    editor.left(false);
    try equal(@as(usize, 0), editor.cursor);
    editor.selectAll();
    editor.right(false);
    try equal(@as(usize, 3), editor.cursor);
    editor.moveTo(99, false);
    try equal(@as(usize, 3), editor.cursor);
}

test "backspace and delete take the selection or one character" {
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("aéb");
    try expect(!editor.delete());
    try expect(editor.backspace());
    try same("aé", editor.slice());
    try expect(editor.backspace());
    try same("a", editor.slice());
    editor.moveTo(0, false);
    try expect(!editor.backspace());
    try expect(editor.delete());
    try same("", editor.slice());
    try editor.set("abc");
    editor.selectAll();
    try expect(editor.delete());
    try same("", editor.slice());
    try editor.set("abc");
    editor.selectAll();
    try expect(editor.backspace());
    try same("", editor.slice());
}

test "a limit keeps whole characters" {
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    editor.limit = 4;
    try expect(try editor.insert("abç"));
    try same("abç", editor.slice());
    try expect(!try editor.insert("ç"));
    try same("abç", editor.slice());
    editor.selectAll();
    try expect(try editor.insert("xyzçw"));
    try same("xyz", editor.slice());
}

test "character boundaries" {
    try equal(@as(usize, 0), editors.previous("é", 2));
    try equal(@as(usize, 0), editors.previous("", 0));
    try equal(@as(usize, 2), editors.following("é", 0));
    try equal(@as(usize, 0), editors.following("", 0));
}

test "word boundaries: spaces and signs are skipped, accents stay in the word" {
    const text = "ação à vista, 12_a";
    try equal(text.len, editors.wordAfter(text, text.len));
    try equal(@as(usize, 6), editors.wordAfter(text, 0));
    try equal(@as(usize, 9), editors.wordAfter(text, 6));
    try equal(@as(usize, 15), editors.wordAfter(text, 9));
    try equal(text.len, editors.wordAfter(text, 15));
    try equal(@as(usize, 17), editors.wordBefore(text, text.len));
    try equal(@as(usize, 10), editors.wordBefore(text, 17));
    try equal(@as(usize, 7), editors.wordBefore(text, 10));
    try equal(@as(usize, 0), editors.wordBefore(text, 7));
    try equal(@as(usize, 0), editors.wordBefore(text, 0));
    try equal(@as(usize, 3), editors.wordAfter("...", 0));
    try equal(@as(usize, 0), editors.wordBefore("...", 3));
}

test "a text far longer than a field takes is cut" {
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    const long: [10_000]u8 = @splat('x');
    try expect(try editor.insert(&long));
    try equal(@as(usize, 4096), editor.slice().len);
    editor.limit = 0;
    try expect(try editor.insert(&long));
    try equal(@as(usize, 14_096), editor.slice().len);
}
