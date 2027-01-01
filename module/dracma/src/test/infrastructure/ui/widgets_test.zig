const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const same = std.testing.expectEqualStrings;

const commands = @import("infrastructure/ui/gfx.zig").commands;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const buttons = @import("infrastructure/ui/widgets.zig").button;
const editors = @import("infrastructure/ui/widgets.zig").editor;
const fields = @import("infrastructure/ui/widgets.zig").field;
const texts = @import("infrastructure/ui/widgets.zig").text;
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

const field_id = uis.Id.root.child("field");
const text_id = field_id.child("text");

fn editFrame(screen: *Screen, editor: *editors.Editor, options: fields.Options) !fields.Result {
    try screen.begin();
    const result = try fields.field(&screen.ui, &screen.theme, .{ .name = "field" }, editor, options);
    _ = try screen.end();
    return result;
}

fn focusField(screen: *Screen, editor: *editors.Editor) !void {
    _ = try editFrame(screen, editor, .{});
    try screen.key(.tab, .{});
    _ = try editFrame(screen, editor, .{});
}

test "a focused field takes typed and pasted text, the keys and Enter" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try screen.feed(.{ .text = "ignored" });
    _ = try editFrame(&screen, &editor, .{});
    try same("", editor.slice());
    try screen.key(.tab, .{});
    _ = try editFrame(&screen, &editor, .{});
    try screen.feed(.{ .text = "abc" });
    var result = try editFrame(&screen, &editor, .{});
    try expect(result.changed and result.focused and !result.submitted);
    try screen.key(.left, .{});
    try screen.key(.left, .{ .shift = true });
    try screen.key(.home, .{});
    try screen.key(.end, .{ .shift = true });
    try screen.key(.right, .{});
    try screen.key(.backspace, .{});
    try screen.key(.home, .{});
    try screen.key(.delete, .{});
    try screen.key(.enter, .{});
    try screen.key(.escape, .{});
    result = try editFrame(&screen, &editor, .{});
    try expect(result.changed and result.submitted);
    try same("b", editor.slice());
    try screen.feed(.{ .paste = "ok\nnext" });
    result = try editFrame(&screen, &editor, .{});
    try same("okb", editor.slice());
    try screen.feed(.{ .paste = "!" });
    _ = try editFrame(&screen, &editor, .{});
    try same("ok!b", editor.slice());
    _ = try editFrame(&screen, &editor, .{});
}

test "Control+A, C, X and V go through the clipboard; other shortcuts are left" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("valor");
    try focusField(&screen, &editor);
    try screen.shortcut('c');
    try screen.shortcut('x');
    _ = try editFrame(&screen, &editor, .{});
    try expect(screen.ui.clipboard.copy == null);
    try screen.shortcut('a');
    try screen.shortcut('c');
    _ = try editFrame(&screen, &editor, .{});
    try same("valor", screen.ui.clipboard.copy.?);
    try screen.shortcut('x');
    try screen.shortcut('v');
    try screen.shortcut('z');
    try screen.feed(.{ .key = .{ .key = .character, .codepoint = 'q' } });
    const result = try editFrame(&screen, &editor, .{});
    try expect(result.changed);
    try same("", editor.slice());
    try expect(screen.ui.clipboard.paste);
}

test "Control with the arrows, Backspace and Delete goes by word; a secret is one word" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("conta de luz");
    try focusField(&screen, &editor);
    try screen.key(.left, .{ .control = true });
    var result = try editFrame(&screen, &editor, .{});
    try expect(!result.changed);
    try equal([2]usize{ 9, 9 }, editor.selection());
    try screen.key(.left, .{ .control = true, .shift = true });
    _ = try editFrame(&screen, &editor, .{});
    try same("de ", editor.selected());
    try screen.key(.right, .{ .control = true });
    _ = try editFrame(&screen, &editor, .{});
    try equal([2]usize{ 8, 8 }, editor.selection());
    try screen.key(.backspace, .{ .control = true });
    result = try editFrame(&screen, &editor, .{});
    try expect(result.changed);
    try same("conta  luz", editor.slice());
    try screen.key(.delete, .{ .control = true });
    try screen.key(.delete, .{ .control = true });
    try screen.key(.home, .{ .control = true });
    _ = try editFrame(&screen, &editor, .{});
    try same("conta ", editor.slice());
    try equal(@as(usize, 0), editor.cursor);
    try editor.set("uma senha");
    try screen.key(.left, .{ .control = true });
    _ = try editFrame(&screen, &editor, .{ .secret = true });
    try equal(@as(usize, 0), editor.cursor);
    try screen.key(.right, .{ .control = true });
    _ = try editFrame(&screen, &editor, .{ .secret = true });
    try equal(editor.slice().len, editor.cursor);
}

test "a press puts the caret under the pointer and dragging selects" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("abcdef");
    _ = try editFrame(&screen, &editor, .{});
    try screen.press(screen.at(text_id, 0));
    _ = try editFrame(&screen, &editor, .{});
    try equal(@as(usize, 0), editor.cursor);
    try screen.move(screen.at(text_id, 1000));
    _ = try editFrame(&screen, &editor, .{});
    try same("abcdef", editor.selected());
    try screen.release(screen.at(text_id, 1000));
    try screen.move(.{ 1, 1 });
    _ = try editFrame(&screen, &editor, .{});
    try screen.feed(.leave);
    try screen.press(screen.at(text_id, 0));
    try screen.feed(.leave);
    _ = try editFrame(&screen, &editor, .{});
    try same("abcdef", editor.selected());
}

test "a long text scrolls to keep the caret in sight" {
    var screen: Screen = undefined;
    try screen.init(120, 40);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("uma descrição bem comprida demais");
    _ = try editFrame(&screen, &editor, .{ .width = .{ .fixed = 120 } });
    _ = try editFrame(&screen, &editor, .{ .width = .{ .fixed = 120 } });
    try expect(editor.offset > 0);
    const end = editor.offset;
    editor.moveTo(0, false);
    _ = try editFrame(&screen, &editor, .{ .width = .{ .fixed = 120 } });
    try equal(@as(i32, 0), editor.offset);
    editor.offset = end * 3;
    editor.moveTo(editor.slice().len, false);
    _ = try editFrame(&screen, &editor, .{ .width = .{ .fixed = 120 } });
    try equal(end, editor.offset);
}

/// Where the caret was drawn, from the start of the text.
fn caretOf(screen: *const Screen) ?i32 {
    const text = screen.rect(text_id);
    for (screen.last) |command| switch (command) {
        .fill => |fill| if (fill.rect.w == 1 and fill.rect.h == text.h) return fill.rect.x - text.x,
        else => {},
    };
    return null;
}

test "the caret goes past each space, and a press lands between two of them" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("e");
    try focusField(&screen, &editor);
    _ = try editFrame(&screen, &editor, .{});
    var carets: [3]i32 = undefined;
    carets[0] = caretOf(&screen).?;
    for (carets[1..]) |*caret| {
        try screen.feed(.{ .text = " " });
        _ = try editFrame(&screen, &editor, .{});
        caret.* = caretOf(&screen).?;
    }
    try expect(carets[0] < carets[1] and carets[1] < carets[2]);
    try screen.feed(.{ .text = "Ótica" });
    _ = try editFrame(&screen, &editor, .{});
    for (carets, 1..) |caret, at| {
        try screen.press(screen.at(text_id, caret));
        _ = try editFrame(&screen, &editor, .{});
        try screen.release(screen.at(text_id, caret));
        _ = try editFrame(&screen, &editor, .{});
        try equal(at, editor.cursor);
    }
    try screen.key(.backspace, .{});
    _ = try editFrame(&screen, &editor, .{});
    try same("e Ótica", editor.slice());
}

var form_canvas: fake.Canvas(320, 140, 320) = .{};

fn form(screen: *Screen, editor: *editors.Editor, checked: *bool) !void {
    try screen.begin();
    const ui = &screen.ui;
    const theme = &screen.theme;
    _ = try ui.open(.{ .name = "form" }, .{ .width = .{ .grow = 1 }, .padding = .all(8), .gap = 8 });
    try texts.label(ui, theme, .{ .name = "label" }, "Descrição", .{ .kind = .caption });
    _ = try fields.field(ui, theme, .{ .name = "field" }, editor, .{ .placeholder = "Ex.: mercado" });
    _ = try buttons.checkbox(ui, theme, .{ .name = "check" }, checked, "Conciliado");
    _ = try ui.open(.{ .name = "row" }, .{ .axis = .row, .gap = 8 });
    _ = try buttons.button(ui, theme, .{ .name = "save" }, "Salvar", .{ .kind = .primary });
    _ = try buttons.button(ui, theme, .{ .name = "cancel" }, "Cancelar", .{});
    _ = try buttons.button(ui, theme, .{ .name = "clear" }, "Limpar", .{ .kind = .quiet });
    try ui.close();
    try ui.close();
    _ = try screen.end();
}

test "a form: placeholder, then text with a selection, a checked box and the three kinds of button" {
    var screen: Screen = undefined;
    try screen.init(320, 140);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    var checked = false;
    try form(&screen, &editor, &checked);
    try form(&screen, &editor, &checked);
    try screen.check("widgets_form_empty", form_canvas.surface());
    try editor.set("Mercado");
    try screen.key(.tab, .{});
    try form(&screen, &editor, &checked);
    try screen.key(.left, .{ .shift = true });
    try screen.key(.left, .{ .shift = true });
    try screen.key(.tab, .{});
    try form(&screen, &editor, &checked);
    try screen.key(.space, .{});
    try form(&screen, &editor, &checked);
    try expect(checked);
    try screen.key(.tab, .{ .shift = true });
    try form(&screen, &editor, &checked);
    try form(&screen, &editor, &checked);
    try screen.check("widgets_form", form_canvas.surface());
}

fn buttonFrame(screen: *Screen, kind: buttons.Kind) !bool {
    try screen.begin();
    const pressed = try buttons.button(&screen.ui, &screen.theme, .{ .name = "b" }, "Ok", .{ .kind = kind });
    _ = try screen.end();
    return pressed;
}

test "a button acts on a click, Enter or Space; held and hovered it changes color" {
    var screen: Screen = undefined;
    try screen.init(200, 60);
    defer screen.deinit();
    const id = uis.Id.root.child("b");
    for ([_]buttons.Kind{ .primary, .secondary, .quiet }) |kind| {
        _ = try buttonFrame(&screen, kind);
        try screen.move(screen.at(id, 2));
        try expect(!try buttonFrame(&screen, kind));
        try screen.press(screen.at(id, 2));
        try expect(!try buttonFrame(&screen, kind));
        try screen.release(screen.at(id, 2));
        try expect(try buttonFrame(&screen, kind));
        try screen.key(.enter, .{});
        try expect(try buttonFrame(&screen, kind));
        try screen.feed(.leave);
    }
    try screen.key(.tab, .{});
    _ = try buttonFrame(&screen, .primary);
    try screen.key(.enter, .{});
    try expect(try buttonFrame(&screen, .primary));
    try screen.key(.space, .{});
    try expect(try buttonFrame(&screen, .primary));
}

test "labels in each kind, cut to their part when it is narrower" {
    var screen: Screen = undefined;
    try screen.init(200, 200);
    defer screen.deinit();
    try screen.begin();
    const kinds = [_]texts.Kind{ .body, .muted, .caption, .title, .heading };
    for (kinds, 0..) |kind, index| try texts.label(&screen.ui, &screen.theme, .{ .index = index }, "Saldo", .{ .kind = kind });
    try texts.label(&screen.ui, &screen.theme, .{ .name = "red" }, "Saldo", .{ .color = screen.theme.palette.negative, .width = .{ .fixed = 10 } });
    const list = try screen.end();
    try expect(list.len > 6);
    try equal(@as(i32, 10), screen.rect(uis.Id.root.child("red")).w);
}

test "a secret field shows stars and keeps its text out of the clipboard" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try editor.set("senha");
    const secret: fields.Options = .{ .secret = true };
    try focusField(&screen, &editor);
    try screen.shortcut('a');
    try screen.shortcut('c');
    _ = try editFrame(&screen, &editor, secret);
    try expect(screen.ui.clipboard.copy == null);
    try screen.shortcut('x');
    _ = try editFrame(&screen, &editor, secret);
    try expect(screen.ui.clipboard.copy == null);
    try same("", editor.slice());
    try editor.set("outra");
    _ = try editFrame(&screen, &editor, secret);
    try screen.press(screen.at(text_id, 0));
    _ = try editFrame(&screen, &editor, secret);
    try equal(@as(usize, 0), editor.cursor);
}

fn glyphsOf(list: []const commands.Command) usize {
    var count: usize = 0;
    for (list) |command| count += @intFromBool(command == .glyph);
    return count;
}

test "what a field shows is still drawn when its editor goes before the frame ends" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    try editor.set("Vaga doze");
    _ = try editFrame(&screen, &editor, .{});
    const drawn = try gpa.dupe(commands.Command, screen.last);
    defer gpa.free(drawn);
    try expect(glyphsOf(drawn) > 0);
    try screen.begin();
    _ = try fields.field(&screen.ui, &screen.theme, .{ .name = "field" }, &editor, .{});
    @memset(editor.text.items, 'i');
    editor.deinit();
    try std.testing.expectEqualDeep(drawn, try screen.end());
}

test "a secret with accents: a star for each character, and the caret never inside one" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    const secret: fields.Options = .{ .secret = true };
    try editor.set("ação");
    _ = try editFrame(&screen, &editor, secret);
    const four = screen.rect(text_id).w;
    try screen.press(screen.at(text_id, @divFloor(four, 2)));
    _ = try editFrame(&screen, &editor, secret);
    try equal(@as(usize, 3), editor.cursor);
    try screen.release(screen.at(text_id, @divFloor(four, 2)));
    try screen.feed(.{ .text = "ú" });
    _ = try editFrame(&screen, &editor, secret);
    try same("açúão", editor.slice());
    try screen.shortcut('a');
    _ = try editFrame(&screen, &editor, secret);
    _ = try editFrame(&screen, &editor, secret);
    try editor.set("abcde");
    _ = try editFrame(&screen, &editor, secret);
    const five = screen.rect(text_id).w;
    try editor.set("áçãéí");
    _ = try editFrame(&screen, &editor, secret);
    try equal(five, screen.rect(text_id).w);
}

test "what is pasted goes to the field that asked for it, or nowhere" {
    var screen: Screen = undefined;
    try screen.init(300, 60);
    defer screen.deinit();
    var editor: editors.Editor = .init(gpa);
    defer editor.deinit();
    try focusField(&screen, &editor);
    try screen.shortcut('v');
    _ = try editFrame(&screen, &editor, .{});
    // The keyboard went to another field before the text came.
    const here = screen.ui.input.asker.?;
    screen.ui.input.asker = here.child("other");
    try screen.feed(.{ .paste = "alheio" });
    _ = try editFrame(&screen, &editor, .{});
    try same("", editor.slice());
    try screen.shortcut('v');
    _ = try editFrame(&screen, &editor, .{});
    try screen.feed(.{ .paste = "meu" });
    _ = try editFrame(&screen, &editor, .{});
    try same("meu", editor.slice());
}
