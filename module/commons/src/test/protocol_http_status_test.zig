const std = @import("std");

test "reason" {
    const status_mod = @import("protocol/http/status.zig");
    try std.testing.expectEqualStrings("OK", status_mod.Status.ok.reason());
}
