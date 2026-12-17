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
