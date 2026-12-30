const std = @import("std");
const linux = std.os.linux;

/// To this thread only, where the signal is blocked: other threads of the test runner may not block it.
fn raise(signal: linux.SIG) void {
    _ = linux.tgkill(linux.getpid(), linux.gettid(), signal);
}

test "a blocked signal is read, by name, until unblocked" {
    const process = @import("process.zig");
    try std.testing.expectEqual(-1, process.signals.handle());
    process.signals.unblock();
    try process.signals.block();
    defer process.signals.unblock();
    try std.testing.expect(process.signals.handle() >= 0);
    raise(.TERM);
    try std.testing.expectEqualStrings("SIGTERM", process.signals.wait());
    raise(.INT);
    try std.testing.expectEqualStrings("SIGINT", process.signals.wait());
}
