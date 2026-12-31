const std = @import("std");
const equal = std.testing.expectEqual;

const reload = @import("application/access.zig").reload;

test "the first reload goes at once; the next waits what is left of the pause" {
    try equal(@as(i64, 0), reload.left(null, 1000, 5));
    try equal(@as(i64, 5000), reload.left(1000, 1000, 5));
    try equal(@as(i64, 1), reload.left(1000, 5999, 5));
    try equal(@as(i64, 0), reload.left(1000, 6000, 5));
    try equal(@as(i64, 0), reload.left(1000, 90_000, 5));
}

test "the refusal says the seconds left, the ones begun counting whole" {
    try std.testing.expectEqualStrings("shell.reload.wait", reload.wait(1).key);
    try equal(@as(u32, 1), reload.wait(1).params[0].plain);
    try equal(@as(u32, 4), reload.wait(4000).params[0].plain);
    try equal(@as(u32, 5), reload.wait(4001).params[0].plain);
}

test "the pause typed is of whole seconds, within its limit" {
    try equal(@as(u32, 1), reload.typed("1").done);
    try equal(@as(u32, 60), reload.typed(" 60 ").done);
    for ([_][]const u8{ "", "0", "61", "2,5", "-1", "cinco" }) |text| {
        const why = reload.typed(text).refused;
        try std.testing.expectEqualStrings("admin.reload.pause.invalid", why.key);
        try equal(@as(u32, 1), why.params[0].plain);
        try equal(@as(u32, 60), why.params[1].plain);
    }

    const config = @import("config.zig");
    try std.testing.expect(config.reload_pause.holds(config.default_reload_pause_s));
}
