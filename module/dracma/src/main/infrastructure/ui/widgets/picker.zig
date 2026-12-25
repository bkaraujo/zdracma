//! A date field and its calendar. The field shows the date and opens the calendar on a click, Enter or Space; the
//! calendar is a dialog, so describe it last, at the root; over another dialog, call `dismiss` before that one takes
//! Escape. In it, the arrows move a day or a week, Page Up/Down a month,
//! Enter or a click picks, Escape closes.
const std = @import("std");

const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");
const dates = @import("infrastructure/ui/widgets/date.zig");
const Date = dates.Date;

/// Whether the calendar is open, and the day the keyboard is on.
pub const Picker = struct { open: bool = false, cursor: Date = .{ .year = 1970, .month = 1, .day = 1 } };

/// One day in the calendar's grid.
const cell = 40;

/// True when it opened the calendar.
pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, value: Date, picker: *Picker) !bool {
    var buffer: [10]u8 = undefined;
    const text = try ui.scratch.dupe(u8, value.format(&buffer));
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const padding: uis.Insets = .symmetric(ui.px(theme.space.medium), 0);
    const width = (try ui.measure("00/00/0000", style))[0] +| 2 * padding.left +| ui.px(2);
    const size: uis.Box = .{ .width = .{ .fixed = width }, .height = .{ .fixed = ui.px(theme.row) }, .padding = padding, .content = .{ 0, 0 } };
    _ = try ui.leaf(key, size);
    const state = try ui.interact(.{ .focusable = true });
    try ui.paint(.{ .fill = .{ .color = buttons.shade(theme, state, theme.palette.surface), .radius = theme.radius } });
    try buttons.outline(ui, theme, state.focused, theme.radius);
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = theme.palette.text, .alignment = .center } });
    if (!buttons.activated(ui, state)) return false;
    picker.* = .{ .open = true, .cursor = value };
    return true;
}

/// Escape closes the calendar, when open, before the dialog under it takes it. True when it did.
pub fn dismiss(ui: *Ui, picker: *Picker) bool {
    if (!picker.open or !ui.input.take(.escape, .{})) return false;
    picker.open = false;
    return true;
}

/// True when the user picked a day into `value`.
pub fn calendar(ui: *Ui, theme: *const themes.Theme, key: uis.Key, value: *Date, picker: *Picker) !bool {
    if (!picker.open) return false;
    steer(ui, picker);

    const i18n = @import("commons/i18n.zig");
    const args = [_]i18n.Arg{
        .{ .name = "month", .value = .{ .text = dates.months[picker.cursor.month - 1] } },
        .{ .name = "year", .value = .{ .plain = @intCast(picker.cursor.year) } },
    };

    const messages = @import("domain/shared/messages.zig");
    const title = try messages.fill(ui.scratch, "widgets.calendar.title", &args);

    const dialogs = @import("infrastructure/ui/widgets/dialog.zig");
    if (try dialogs.begin(ui, theme, key, title, cell * 7 + theme.space.huge * 2)) picker.open = false;
    try header(ui, theme, picker);
    var picked = try grid(ui, theme, value.*, picker);
    try dialogs.foot(ui);
    try dialogs.actions(ui, theme);
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) picker.open = false;
    try ui.close();
    try dialogs.end(ui);
    if (ui.input.take(.enter, .{})) picked = picker.cursor;
    const day = picked orelse return false;
    picker.open = false;
    defer value.* = day;
    return day.serial() != value.serial();
}

/// Arrows and Page Up/Down move the day the keyboard is on.
fn steer(ui: *Ui, picker: *Picker) void {
    const input = &ui.input;
    const cursor = picker.cursor;
    if (input.take(.left, .{})) go(picker, cursor.addDays(-1));
    if (input.take(.right, .{})) go(picker, cursor.addDays(1));
    if (input.take(.up, .{})) go(picker, cursor.addDays(-7));
    if (input.take(.down, .{})) go(picker, cursor.addDays(7));
    if (input.take(.page_up, .{})) go(picker, cursor.addMonths(-1));
    if (input.take(.page_down, .{})) go(picker, cursor.addMonths(1));
}

/// To `day`, when it is of the years 1 to 9999, the ones a ledger keeps.
fn go(picker: *Picker, day: Date) void {
    if (day.year >= 1 and day.year <= 9999) picker.cursor = day;
}

/// The month buttons and the weekdays' initials.
fn header(ui: *Ui, theme: *const themes.Theme, picker: *Picker) !void {
    _ = try ui.open(.{ .name = "months" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .between });
    if (try buttons.button(ui, theme, .{ .name = "previous" }, "<", .{ .kind = .quiet })) go(picker, picker.cursor.addMonths(-1));
    if (try buttons.button(ui, theme, .{ .name = "next" }, ">", .{ .kind = .quiet })) go(picker, picker.cursor.addMonths(1));
    try ui.close();
    _ = try ui.open(.{ .name = "weekdays" }, .{ .axis = .row });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    for (dates.weekdays, 0..) |initial, index| {
        const options: texts.Options = .{ .kind = .caption, .width = .{ .fixed = ui.px(cell) }, .alignment = .center };
        try texts.label(ui, theme, .{ .index = index }, initial, options);
    }
    try ui.close();
}

/// Six weeks from the Sunday on or before the month's first day; the day clicked, if any.
fn grid(ui: *Ui, theme: *const themes.Theme, value: Date, picker: *const Picker) !?Date {
    const first = picker.cursor.first();
    const start = first.addDays(-@as(i64, first.weekday()));
    var picked: ?Date = null;
    _ = try ui.open(.{ .name = "days" }, .{});
    for (0..6) |week| {
        _ = try ui.open(.{ .index = week }, .{ .axis = .row });
        for (0..7) |weekday| {
            const day = start.addDays(@intCast(week * 7 + weekday));
            if (try dayCell(ui, theme, day, .{ .value = value, .cursor = picker.cursor })) picked = day;
        }
        try ui.close();
    }
    try ui.close();
    return picked;
}

const Marks = struct { value: Date, cursor: Date };

/// A day of the month shown takes clicks; the others are blank.
fn dayCell(ui: *Ui, theme: *const themes.Theme, day: Date, marks: Marks) !bool {
    const side: uis.Size = .{ .fixed = ui.px(cell) };
    _ = try ui.leaf(.{ .index = day.day }, .{ .width = side, .height = side });
    if (day.month != marks.cursor.month) return false;
    const state = try ui.interact(.{});
    const chosen = day.serial() == marks.value.serial();
    const background = if (chosen) theme.palette.primary else buttons.shade(theme, state, theme.palette.raised);
    try ui.paint(.{ .fill = .{ .color = background, .radius = theme.radius } });
    if (day.serial() == marks.cursor.serial()) try buttons.outline(ui, theme, true, theme.radius);
    const buffer = [2]u8{ '0' + day.day / 10, '0' + day.day % 10 };
    const text = try ui.scratch.dupe(u8, if (day.day < 10) buffer[1..] else buffer[0..]);
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const color = if (chosen) theme.palette.on_primary else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = color, .alignment = .center } });
    return state.clicked;
}
