//! The display of Configuração: the font of the side bar and that of the screens, typed or by Control and the wheel,
//! and how fast the wheel scrolls.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const stores = @import("infrastructure/persistence/settings_file.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const card = desks.content.child("display");

fn field(index: usize) uis.Id {
    return card.child("numbers").at(index).child("value");
}

/// `steps` notches of the wheel over the middle of `part`, with Control; down is positive. Whether it asks for a frame.
fn turn(desk: *Desk, part: uis.Id, steps: i32) !bool {
    const rect = desk.rect(part);
    const x = rect.x + @divFloor(rect.w, 2);
    const y = rect.y + @divFloor(rect.h, 2);
    try desk.event(.{ .pointer_motion = .{ .x = x, .y = y } });
    const host: @import("infrastructure/ui/platform/app.zig").Host = .{ .context = undefined, .copyFn = undefined, .pasteFn = undefined };
    const asked = try desk.application.app().event(.{ .scroll = .{ .dy = steps * 640, .steps_y = steps, .x = x, .y = y, .modifiers = .{ .control = true } } }, host);
    try desk.draw();
    return asked;
}

fn type_(desk: *Desk, index: usize, text: []const u8) !void {
    try desk.click(field(index));
    try desk.press(.home, .{});
    try desk.press(.end, .{ .shift = true });
    try desk.write(text);
}

test "Control and the wheel change the font of what is under the pointer, in the same frame, and it scrolls nothing" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    const settings = &desk.application.preferences.settings;
    const grid = desks.content.child("screen").child("grid");
    const item = desks.side.child("foot").child("conflicts");
    const side = desk.rect(desks.side);
    const bar = desk.rect(desks.bar);
    const row = desk.rect(item).h;

    try expect(try turn(&desk, grid, -7));
    try equal(@as(u8, 21), settings.of(.FONT_SCREENS));
    try equal(@as(u8, 14), settings.of(.FONT_SIDE));
    try expect(desk.rect(desks.bar).h > bar.h);
    try equal(side, desk.rect(desks.side));
    try equal(row, desk.rect(item).h);
    try equal(@as(i32, 0), desk.application.screens.evolution.scroll.top);

    const wide = desk.rect(desks.bar).h;
    try expect(try turn(&desk, desks.side, -7));
    try equal(@as(u8, 21), settings.of(.FONT_SIDE));
    try equal(@divFloor(row * 3, 2), desk.rect(item).h);
    try equal(@divFloor(side.w * 3, 2), desk.rect(desks.side).w);
    try equal(wide, desk.rect(desks.bar).h);
    try equal(desks.width, desk.rect(desks.content).right());

    // Past the end of the range nothing changes, and no frame is asked.
    try expect(try turn(&desk, grid, 90));
    try equal(@as(u8, 10), settings.of(.FONT_SCREENS));
    try expect(!try turn(&desk, grid, 1));
}

test "the font changed by the wheel is kept once it rests, or when the app closes" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    {
        var desk: Desk = undefined;
        try desk.init(false);
        defer desk.deinit();
        try desk.application.preferences.load(.{ .io = io, .dir = tmp.dir }, a);
        try desk.draw();
        _ = try turn(&desk, desks.content, -1);
        try equal(@as(?i64, 500), desk.application.app().wake());
        try desk.wait(499);
        try equal(@as(?u8, null), (try stores.load(io, tmp.dir, a)).values.get(.FONT_SCREENS));
        try desk.wait(1);
        try equal(@as(?u8, 15), (try stores.load(io, tmp.dir, a)).values.get(.FONT_SCREENS));
        try equal(@as(?i64, null), desk.application.app().wake());
        _ = try turn(&desk, desks.side, -1);
    }
    try equal(@as(?u8, 15), (try stores.load(io, tmp.dir, a)).values.get(.FONT_SIDE));

    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    try desk.application.preferences.load(.{ .io = io, .dir = tmp.dir }, a);
    try desk.draw();
    // A folder where the file's name is taken by a folder that is not empty.
    try tmp.dir.deleteFile(io, stores.file_name);
    try tmp.dir.createDirPath(io, stores.file_name ++ "/inside");
    _ = try turn(&desk, desks.content, -1);
    try desk.wait(500);
    try strings("Não foi possível gravar a configuração.", desk.application.preferences.toasts.text(0));
    try equal(@as(u8, 16), desk.application.preferences.settings.of(.FONT_SCREENS));
    // Closing with a font that can't be kept still closes.
    _ = try turn(&desk, desks.content, -1);
}

test "without the side bar (Entrar, or nothing drawn yet) the wheel changes the font of the screens" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    try desk.event(.{ .scroll = .{ .steps_y = -1, .x = 5, .y = 5, .modifiers = .{ .control = true } } });
    try equal(@as(u8, 15), desk.application.preferences.settings.of(.FONT_SCREENS));
    try equal(@as(u8, 14), desk.application.preferences.settings.of(.FONT_SIDE));
}

test "Configuração: the numbers of the display are checked, saved together and used at once" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    const preferences = &desk.application.preferences;
    try preferences.load(.{ .io = io, .dir = desk.tmp.dir }, desk.keep.allocator());
    desk.application.shell.screen = .settings;
    try desk.draw();
    try desk.draw();
    for ([_][]const u8{ "1", "14", "14" }, &preferences.display) |text, *editor| try strings(text, editor.slice());
    try type_(&desk, 0, "4");
    try type_(&desk, 1, "99");
    const before = desk.rect(card);
    try desk.key(.enter);
    try strings("settings.FONT_SIDE.range", preferences.display_said.text());
    try equal(before, desk.rect(card));
    try equal(@as(u8, 1), preferences.settings.of(.SCROLL_FACTOR));

    // The wheel changes its own field; what is typed in the others stays.
    _ = try turn(&desk, card, -1);
    try strings("15", preferences.display[2].slice());
    try strings("99", preferences.display[1].slice());
    try type_(&desk, 1, "16");
    try desk.click(card.child("actions").child("save"));
    try strings("", preferences.display_said.text());
    try equal(@as(u8, 1), preferences.toasts.count);
    const stored = try stores.load(io, desk.tmp.dir, desk.keep.allocator());
    for ([_]@import("domain/preferences/settings.zig").Setting{ .SCROLL_FACTOR, .FONT_SIDE, .FONT_SCREENS }, [_]u8{ 4, 16, 15 }) |setting, value| {
        try equal(@as(?u8, value), stored.values.get(setting));
    }

    try desk.tmp.dir.deleteFile(io, stores.file_name);
    try desk.tmp.dir.createDirPath(io, stores.file_name ++ "/inside");
    try type_(&desk, 0, "9");
    try desk.key(.enter);
    try strings("Não foi possível gravar a configuração.", preferences.display_said.text());
    try equal(@as(u8, 4), preferences.settings.of(.SCROLL_FACTOR));
}

test "in a low window Configuração scrolls to the display" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    desk.application.shell.screen = .settings;
    desk.size = .{ 1280, 420 };
    try desk.draw();
    try desk.draw();
    const save = card.child("actions").child("save");
    try expect(desk.rect(save).bottom() > 420);
    const notices = desk.rect(desks.content.child("notices"));
    try desk.event(.{ .pointer_motion = .{ .x = notices.x + 20, .y = notices.y + 20 } });
    try desk.event(.{ .scroll = .{ .dy = 5000 * 64 } });
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(save).bottom() <= 420);
}

test "the factor makes a table go farther with the same turn of the wheel" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.evolution);
    desk.size = .{ 1280, 300 };
    try desk.draw();
    try desk.draw();
    const values = desk.rect(desks.content.child("screen").child("grid").child("body").child("values"));
    const scroll = &desk.application.screens.evolution.scroll;
    for ([_]u8{ 1, 5 }) |factor| {
        scroll.top = 0;
        desk.application.preferences.settings.values.set(.SCROLL_FACTOR, factor);
        try desk.event(.{ .pointer_motion = .{ .x = values.x + 20, .y = values.y + 20 } });
        try desk.event(.{ .scroll = .{ .dy = 10 * 64, .steps_y = 1 } });
        try desk.draw();
        try equal(@as(i32, 10) * factor, scroll.top);
    }
}
