const std = @import("std");

test "a PostgreSQL older than the security fixes of its major is refused" {
    const startup = @import("infrastructure/persistence/schema/startup.zig");
    for ([_]u32{ 150020, 150021, 160016, 170012, 180007, 180008, 190000 }) |number| {
        try std.testing.expect(startup.supported(number));
    }
    for ([_]u32{ 90624, 140099, 150019, 160015, 170011, 180006 }) |number| {
        try std.testing.expect(!startup.supported(number));
    }
}
