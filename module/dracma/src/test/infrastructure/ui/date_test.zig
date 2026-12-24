const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const same = std.testing.expectEqualStrings;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const dates = @import("infrastructure/ui/widgets/date.zig");
const Date = dates.Date;
const pickers = @import("infrastructure/ui/widgets/picker.zig");
const fake = @import("support/fake.zig");
const screens = @import("support/screen.zig");
const Screen = screens.Screen;

fn date(year: i32, month: u8, day: u8) Date {
    return .{ .year = year, .month = month, .day = day };
}

test "dates count days from 1970 both ways and know their weekday" {
    try equal(@as(i64, 0), date(1970, 1, 1).serial());
    try equal(@as(i64, 11017), date(2000, 3, 1).serial());
    try equal(@as(i64, -1), date(1969, 12, 31).serial());
    try equal(date(2026, 12, 15), Date.fromSerial(date(2026, 12, 15).serial()));
    var days: i64 = -800_000;
    while (days < 800_000) : (days += 997) try equal(days, Date.fromSerial(days).serial());
    try equal(@as(u8, 2), date(2026, 12, 15).weekday());
    try equal(@as(u8, 4), date(1970, 1, 1).weekday());
    try equal(date(2027, 1, 1), date(2026, 12, 31).addDays(1));
}

test "months have their lengths; adding months keeps the day or takes the month's last" {
    try expect(dates.leap(2024) and dates.leap(2000) and !dates.leap(1900) and !dates.leap(2023));
    try equal(@as(u8, 29), dates.daysIn(2024, 2));
    try equal(@as(u8, 28), dates.daysIn(2023, 2));
    try equal(@as(u8, 30), dates.daysIn(2026, 4));
    try equal(date(2024, 2, 29), date(2024, 1, 31).addMonths(1));
    try equal(date(2027, 1, 15), date(2026, 12, 15).addMonths(1));
    try equal(date(2025, 12, 15), date(2026, 1, 15).addMonths(-1));
    try equal(date(2026, 12, 1), date(2026, 12, 15).first());
}

test "dates are written dd/mm/aaaa and read back; what is not a date is not read" {
    var buffer: [10]u8 = undefined;
    try same("05/03/2026", date(2026, 3, 5).format(&buffer));
    try same("31/12/9999", date(12000, 12, 31).format(&buffer));
    try same("01/01/0000", date(-5, 1, 1).format(&buffer));
    try equal(@as(?Date, date(2026, 12, 15)), dates.parse("15/12/2026"));
    try equal(@as(?Date, date(2024, 2, 29)), dates.parse(" 29/2/2024 "));
    const wrong = [_][]const u8{
        "29/02/2023", "31/04/2026", "0/1/2026", "1/13/2026", "1/0/2026", "1/1/999",  "1/1/2026/1",
        "1/1",        "",           "a/1/2026", "123/1/2026", "/1/2026", "1//2026", "1/1/",
    };
    for (wrong) |text| try equal(@as(?Date, null), dates.parse(text));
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
