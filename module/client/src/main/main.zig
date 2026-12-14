//! The client: the entry point of the platform being compiled.
const builtin = @import("builtin");

const platform = switch (builtin.os.tag) {
    .linux => if (builtin.abi.isAndroid()) @import("platform/android/main.zig") else @import("platform/linux/main.zig"),
    .windows => @import("platform/windows/main.zig"),
    else => @compileError("unsupported platform"),
};

pub const main = platform.main;

// Compiles the catalog: a message missing in one language fails the build.
comptime {
    _ = @import("domain/messages.zig").load;
}
