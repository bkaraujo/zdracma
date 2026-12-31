const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const dates = @import("commons/time.zig").date;
const Date = dates.Date;
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const pickers = @import("infrastructure/ui/widgets/picker.zig");
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

fn date(year: u16, month: u8, day: u8) Date {
    return .{ .year = year, .month = month, .day = day };
}

const field_id = uis.Id.root.child("date");
const card = uis.Id.root.child("calendar").child("card");

/// The field and, when open, the calendar; true when a day was picked.
fn pickerFrame(screen: *Screen, value: *Date, picker: *pickers.Picker) !bool {
    try screen.begin();
    if (try pickers.field(&screen.ui, &screen.theme, .{ .name = "date" }, value.*, picker)) try expect(picker.open);
    const picked = try pickers.calendar(&screen.ui, &screen.theme, .{ .name = "calendar" }, value, picker);
    _ = try screen.end();
    return picked;
}

fn cell(week: usize, number: usize) uis.Id {
    return card.child("days").at(week).at(number);
}

fn click(screen: *Screen, value: *Date, picker: *pickers.Picker, id: uis.Id) !bool {
    try screen.move(screen.at(id, 6));
    try screen.press(screen.at(id, 6));
    _ = try pickerFrame(screen, value, picker);
    try screen.release(screen.at(id, 6));
    return pickerFrame(screen, value, picker);
}

var calendar_canvas: fake.Canvas(400, 460, 400) = .{};

test "the date field opens the calendar; a click on a day picks it" {
    var screen: Screen = undefined;
    try screen.init(400, 460);
    defer screen.deinit();
    var value = date(2026, 12, 15);
    var picker: pickers.Picker = .{};
    try expect(!try pickerFrame(&screen, &value, &picker));
    try expect(!try click(&screen, &value, &picker, field_id));
    try expect(picker.open);
    try equal(value, picker.cursor);
    try screen.move(screen.at(cell(2, 16), 6));
    _ = try pickerFrame(&screen, &value, &picker);
    _ = try pickerFrame(&screen, &value, &picker);
    try screen.check("picker_calendar", calendar_canvas.surface());
    try expect(!try click(&screen, &value, &picker, cell(0, 30)));
    try expect(picker.open);
    try expect(try click(&screen, &value, &picker, cell(1, 8)));
    try equal(date(2026, 12, 8), value);
    try expect(!picker.open);
    _ = try pickerFrame(&screen, &value, &picker);
    try expect(!try click(&screen, &value, &picker, field_id));
    try expect(!try click(&screen, &value, &picker, cell(1, 8)));
    try expect(!picker.open);
}

test "in the calendar the keys move the day, Enter picks, Escape and Cancel close" {
    var screen: Screen = undefined;
    try screen.init(400, 460);
    defer screen.deinit();
    var value = date(2026, 12, 15);
    var picker: pickers.Picker = .{};
    _ = try pickerFrame(&screen, &value, &picker);
    try screen.key(.tab, .{});
    _ = try pickerFrame(&screen, &value, &picker);
    try screen.key(.enter, .{});
    _ = try pickerFrame(&screen, &value, &picker);
    try expect(picker.open);
    for ([_]@import("infrastructure/ui/toolkit/input.zig").Key{ .right, .right, .left, .down, .up, .up, .page_down, .page_down, .page_up }) |which| {
        try screen.key(which, .{});
        _ = try pickerFrame(&screen, &value, &picker);
    }
    try equal(date(2027, 1, 9), picker.cursor);
    try screen.key(.enter, .{});
    try expect(try pickerFrame(&screen, &value, &picker));
    try equal(date(2027, 1, 9), value);
    picker.open = true;
    try expect(!try click(&screen, &value, &picker, card.child("months").child("next")));
    try equal(date(2027, 2, 9), picker.cursor);
    try expect(!try click(&screen, &value, &picker, card.child("months").child("previous")));
    try expect(!try click(&screen, &value, &picker, card.child("months").child("previous")));
    try equal(date(2026, 12, 9), picker.cursor);
    try expect(!try click(&screen, &value, &picker, card.child("actions").child("cancel")));
    try expect(!picker.open);
    picker.open = true;
    try screen.key(.escape, .{});
    try expect(!try pickerFrame(&screen, &value, &picker));
    try expect(!picker.open);
}

test "the calendar stays in the years 1 to 9999" {
    var screen: Screen = undefined;
    try screen.init(400, 460);
    defer screen.deinit();
    var value = date(1, 1, 15);
    var picker: pickers.Picker = .{ .open = true, .cursor = value };
    try screen.key(.page_up, .{});
    _ = try pickerFrame(&screen, &value, &picker);
    try equal(date(1, 1, 15), picker.cursor);
    picker.cursor = date(9999, 12, 31);
    try screen.key(.right, .{});
    _ = try pickerFrame(&screen, &value, &picker);
    try equal(date(9999, 12, 31), picker.cursor);
}
