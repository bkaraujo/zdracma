const std = @import("std");

test "a limit takes its two ends and refuses what is past them" {
    const limit = @import("domain/shared/limit.zig").Limit.of(.{ .id = "test.value", .min = 2, .max = 4 });
    try std.testing.expect(limit.under(1) and !limit.under(2));
    try std.testing.expect(limit.over(5) and !limit.over(4));
    try std.testing.expect(limit.holds(2) and limit.holds(4));
    try std.testing.expect(!limit.holds(1) and !limit.holds(5));
    const open = @import("domain/shared/limit.zig").Limit.of(.{ .id = "test.open", .min = 1 });
    try std.testing.expect(!open.over(std.math.maxInt(u32)));
}
