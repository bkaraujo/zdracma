const std = @import("std");
const status_mod = @import("protocol/http/status.zig");

test "reason" {
    try std.testing.expectEqualStrings("OK", status_mod.Status.ok.reason());
}
