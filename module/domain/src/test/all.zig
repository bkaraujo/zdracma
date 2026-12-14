test {
    _ = @import("domain.zig");
    _ = @import("messages_test.zig");
}

test "deliberately broken: CI must turn red (do not merge)" {
    try @import("std").testing.expect(false);
}
