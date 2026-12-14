const std = @import("std");
const settings = @import("settings.zig");

const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;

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
