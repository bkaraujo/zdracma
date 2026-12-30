const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

const settings = @import("domain/preferences/settings.zig");

test "takes whole seconds from 1 to 60" {
    var all: settings.Settings = .{};
    try equal(@as(u8, 3), settings.get(&all, "DURATION_TOAST").done);
    try equal(@as(u8, 5), settings.get(&all, "DURATION_HIGHLIGHT").done);
    for ([_][]const u8{ "10", " 1 ", "60", "+7" }, [_]u8{ 10, 1, 60, 7 }) |text, value| {
        try equal(value, settings.set(&all, "DURATION_TOAST", text).done);
    }
    for ([_][]const u8{ "0", "61", "1.5", "rápido", "", "1_0" }) |text| {
        try equalText("settings.DURATION_TOAST.range", settings.set(&all, "DURATION_TOAST", text).refused.key);
    }
    for ([_][]const u8{ "-1", "120" }) |text| {
        try equalText("settings.DURATION_HIGHLIGHT.range", settings.set(&all, "DURATION_HIGHLIGHT", text).refused.key);
    }
    try equal(@as(u8, 7), settings.get(&all, "DURATION_TOAST").done);
    try equalText("settings.not_found", settings.get(&all, "DURATION_NOTHING").refused.key);
    try equalText("settings.not_found", settings.set(&all, "DURATION_NOTHING", "1").refused.key);
}

test "reads an invalid stored value as the default" {
    var all: settings.Settings = .{};
    for ([_][]const u8{ "rápido", "0", "61" }) |stored| {
        all.load(.DURATION_HIGHLIGHT, stored);
        try equal(@as(u8, 5), settings.get(&all, "DURATION_HIGHLIGHT").done);
    }
    all.load(.DURATION_HIGHLIGHT, " 7 ");
    try equal(@as(u8, 7), settings.get(&all, "DURATION_HIGHLIGHT").done);
}

test "the notices' place and how many show at once have ranges of their own" {
    var all: settings.Settings = .{};
    try equal(@as(u8, 6), all.of(.TOAST_POSITION));
    try equal(@as(u8, 3), all.of(.TOAST_LIMIT));
    try equal(@as(u8, 1), settings.set(&all, "TOAST_POSITION", "1").done);
    try equalText("settings.TOAST_POSITION.range", settings.set(&all, "TOAST_POSITION", "7").refused.key);
    try equal(@as(u8, 5), settings.set(&all, "TOAST_LIMIT", "5").done);
    try equalText("settings.TOAST_LIMIT.range", settings.set(&all, "TOAST_LIMIT", "6").refused.key);
    try equal(@as(u8, 1), all.of(.TOAST_POSITION));
}

test "a preference as the account keeps it: the setting by its rule, and the theme by its name" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const font = (try settings.checked(a, .{ .name = "FONT_SIDE", .value = " +16 " })).done;
    try equalText("FONT_SIDE", font.name);
    try equalText("16", font.value);
    try equalText("dark", (try settings.checked(a, .{ .name = "THEME", .value = "dark" })).done.value);
    try equalText("settings.THEME.invalid", (try settings.checked(a, .{ .name = "THEME", .value = "1" })).refused.key);
    try equalText("settings.FONT_SIDE.range", (try settings.checked(a, .{ .name = "FONT_SIDE", .value = "9" })).refused.key);
    try equalText("settings.not_found", (try settings.checked(a, .{ .name = "theme", .value = "dark" })).refused.key);
}

test "the scroll and the fonts: their defaults and ranges; a step stops at the end of the range" {
    var all: settings.Settings = .{};
    for ([_]settings.Setting{ .SCROLL_FACTOR, .FONT_SIDE, .FONT_SCREENS }, [_]u8{ 1, 14, 14 }) |setting, value| try equal(value, all.of(setting));
    try equal(@as(u8, 10), settings.set(&all, "SCROLL_FACTOR", "10").done);
    try equalText("settings.SCROLL_FACTOR.range", settings.set(&all, "SCROLL_FACTOR", "11").refused.key);
    try equalText("settings.FONT_SIDE.range", settings.set(&all, "FONT_SIDE", "9").refused.key);
    try equalText("settings.FONT_SCREENS.range", settings.set(&all, "FONT_SCREENS", "25").refused.key);
    try equal(@as(u8, 16), all.stepped(.FONT_SIDE, 2));
    try equal(@as(u8, 10), all.stepped(.FONT_SIDE, -9));
    try equal(@as(u8, 24), all.stepped(.FONT_SIDE, std.math.maxInt(i32)));
}
