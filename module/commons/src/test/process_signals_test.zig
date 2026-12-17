const std = @import("std");
const linux = std.os.linux;

const signals = @import("process/signals.zig");

/// To this thread only, where the signal is blocked: other threads of the test runner may not block it.
fn raise(signal: linux.SIG) void {
    _ = linux.tgkill(linux.getpid(), linux.gettid(), signal);
}

test "a blocked signal is read, by name, until unblocked" {
    try std.testing.expectEqual(-1, signals.handle());
    signals.unblock();
    try signals.block();
    defer signals.unblock();
    try std.testing.expect(signals.handle() >= 0);
    raise(.TERM);
    try std.testing.expectEqualStrings("SIGTERM", signals.wait());
    raise(.INT);
    try std.testing.expectEqualStrings("SIGINT", signals.wait());
}
