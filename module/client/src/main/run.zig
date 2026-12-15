//! The client mode of `dracma`: the entry point of the platform being compiled.
const std = @import("std");
const builtin = @import("builtin");
const applications = @import("app/app.zig");

const platform = switch (builtin.os.tag) {
    .linux => if (builtin.abi.isAndroid()) @import("platform/android/main.zig") else @import("platform/linux/main.zig"),
    .windows => @import("platform/windows/main.zig"),
    else => @compileError("unsupported platform"),
};

/// The app lives as long as the platform's loop.
// coverage: off
pub fn run(init: std.process.Init) void {
    var application: applications.Application = .init(init.gpa);
    defer application.deinit();
    platform.main(init, application.app());
}

// Compiles the catalog: a message missing in one language fails the build.
comptime {
    _ = @import("domain/messages.zig").load;
}
