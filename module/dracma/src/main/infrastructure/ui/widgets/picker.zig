//! A date field and its calendar. The field shows the date and opens the calendar on a click, Enter or Space; the
//! calendar is a dialog, so describe it last, at the root; over another dialog, call `dismiss` before that one takes
//! Escape. In it, the arrows move a day or a week, Page Up/Down a month,
//! Enter or a click picks, Escape closes.
const std = @import("std");

const date = @import("commons/time.zig").date;
const Date = date.Date;
const messages = @import("domain/shared.zig").messages;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;
const buttons = @import("infrastructure/ui/widgets/button.zig");

/// Whether the calendar is open, and the day the keyboard is on.
pub const Picker = struct { open: bool = false, cursor: Date = .{ .year = 1970, .month = 1, .day = 1 } };

/// One day in the calendar's grid.
const cell = 40;

/// The names of the months, January first, as the title of the calendar shows them.
const months = [12][]const u8{
    messages.text("widgets.month.1"),
    messages.text("widgets.month.2"),
    messages.text("widgets.month.3"),
    messages.text("widgets.month.4"),
    messages.text("widgets.month.5"),
    messages.text("widgets.month.6"),
    messages.text("widgets.month.7"),
    messages.text("widgets.month.8"),
    messages.text("widgets.month.9"),
    messages.text("widgets.month.10"),
    messages.text("widgets.month.11"),
    messages.text("widgets.month.12"),
};

/// The initials of the days of the week, Sunday first.
const weekdays = [7][]const u8{
    messages.text("widgets.weekday.0"),
    messages.text("widgets.weekday.1"),
    messages.text("widgets.weekday.2"),
    messages.text("widgets.weekday.3"),
    messages.text("widgets.weekday.4"),
    messages.text("widgets.weekday.5"),
    messages.text("widgets.weekday.6"),
};

/// True when it opened the calendar.
pub fn field(ui: *Ui, theme: *const themes.Theme, key: uis.Key, value: Date, picker: *Picker) !bool {
    const text = try date.text(ui.scratch, value);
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

/// True when the user picked a day into `value`.
pub fn calendar(ui: *Ui, theme: *const themes.Theme, key: uis.Key, value: *Date, picker: *Picker) !bool {
    if (!picker.open) return false;
    steer(ui, picker);

    const i18n = @import("commons/i18n.zig");
    const args = [_]i18n.Arg{
        .{ .name = "month", .value = .{ .text = months[picker.cursor.month - 1] } },
        .{ .name = "year", .value = .{ .plain = picker.cursor.year } },
    };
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
    const changed = !date.eql(day, value.*);
    if (changed) ui.input.edited();
    return changed;
}

/// Arrows and Page Up/Down move the day the keyboard is on.
fn steer(ui: *Ui, picker: *Picker) void {
    const input = &ui.input;
    const cursor = picker.cursor;
    if (input.take(.left, .{})) go(picker, date.addDays(cursor, -1));
    if (input.take(.right, .{})) go(picker, date.addDays(cursor, 1));
    if (input.take(.up, .{})) go(picker, date.addDays(cursor, -7));
    if (input.take(.down, .{})) go(picker, date.addDays(cursor, 7));
    if (input.take(.page_up, .{})) go(picker, date.addMonths(cursor, -1));
    if (input.take(.page_down, .{})) go(picker, date.addMonths(cursor, 1));
}

/// To `day`, when it is of the years 1 to 9999, the ones a ledger keeps.
fn go(picker: *Picker, day: Date) void {
    if (date.valid(day)) picker.cursor = day;
}

/// The month buttons and the weekdays' initials.
fn header(ui: *Ui, theme: *const themes.Theme, picker: *Picker) !void {
    _ = try ui.open(.{ .name = "months" }, .{ .axis = .row, .width = .{ .grow = 1 }, .justify = .between });
    if (try buttons.button(ui, theme, .{ .name = "previous" }, "<", .{ .kind = .quiet })) go(picker, date.addMonths(picker.cursor, -1));
    if (try buttons.button(ui, theme, .{ .name = "next" }, ">", .{ .kind = .quiet })) go(picker, date.addMonths(picker.cursor, 1));
    try ui.close();
    _ = try ui.open(.{ .name = "weekdays" }, .{ .axis = .row });

    const texts = @import("infrastructure/ui/widgets/text.zig");
    for (weekdays, 0..) |initial, index| {
        const options: texts.Options = .{ .kind = .caption, .width = .{ .fixed = ui.px(cell) }, .alignment = .center };
        try texts.label(ui, theme, .{ .index = index }, initial, options);
    }
    try ui.close();
}

/// Six weeks from the Sunday on or before the month's first day; the day clicked, if any.
fn grid(ui: *Ui, theme: *const themes.Theme, value: Date, picker: *const Picker) !?Date {
    const first = date.first(date.monthOf(picker.cursor));
    const start = date.addDays(first, -@as(i32, date.weekday(first)));
    var picked: ?Date = null;
    _ = try ui.open(.{ .name = "days" }, .{});
    for (0..6) |week| {
        _ = try ui.open(.{ .index = week }, .{ .axis = .row });
        for (0..7) |weekday| {
            const day = date.addDays(start, @intCast(week * 7 + weekday));
            if (try dayCell(ui, theme, day, .{ .value = value, .cursor = picker.cursor })) picked = day;
        }
        try ui.close();
    }
    try ui.close();
    return picked;
}

/// The days that stand out in the grid: the date of the field, filled, and the one the keyboard is on, outlined.
const Marks = struct { value: Date, cursor: Date };

/// A day of the month shown takes clicks; the others are blank.
fn dayCell(ui: *Ui, theme: *const themes.Theme, day: Date, marks: Marks) !bool {
    const side: uis.Size = .{ .fixed = ui.px(cell) };
    _ = try ui.leaf(.{ .index = day.day }, .{ .width = side, .height = side });
    if (day.month != marks.cursor.month) return false;
    const state = try ui.interact(.{});
    const chosen = date.eql(day, marks.value);
    const background = if (chosen) theme.palette.primary else buttons.shade(theme, state, theme.palette.raised);
    try ui.paint(.{ .fill = .{ .color = background, .radius = theme.radius } });
    if (date.eql(day, marks.cursor)) try buttons.outline(ui, theme, true, theme.radius);
    const buffer = [2]u8{ '0' + day.day / 10, '0' + day.day % 10 };
    const text = try ui.scratch.dupe(u8, if (day.day < 10) buffer[1..] else buffer[0..]);
    const style = themes.style(themes.regular, theme.sizes.body, ui.scale);
    const color = if (chosen) theme.palette.on_primary else theme.palette.text;
    try ui.paint(.{ .text = .{ .text = text, .style = style, .color = color, .alignment = .center } });
    return state.clicked;
}
