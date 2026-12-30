const std = @import("std");

test "reason" {
    const http = @import("protocol/http.zig");
    try std.testing.expectEqualStrings("OK", http.Status.ok.reason());
}
