//! The only binary: `dracma [server|client|standalone]`; without the argument, `dracma.mode` of `application.yaml`.

const std = @import("std");
const builtin = @import("builtin");
const messages = @import("domain/messages.zig");
const modes = @import("mode.zig");
const server = @import("server/run.zig");
const client = @import("client/run.zig");

/// The server needs libc and POSIX sockets; elsewhere, and in `zig build cross`, there is only the client.
const has_server = builtin.os.tag == .linux and !builtin.abi.isAndroid() and builtin.link_libc;

// coverage: off
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const argument: ?[]const u8 = if (args.len > 1) args[1] else null;
    if (has_server) {
        try hosted(init, argument);
    } else {
        if (try modes.parse(argument, .client) != .client) return error.ServerUnsupported;
        client.run(init);
    }
}

/// Where there is a server: the configuration says the mode and how to serve.
// coverage: off
fn hosted(init: std.process.Init, argument: ?[]const u8) !void {
    const arena = init.arena.allocator();
    const path = init.environ_map.get("DRACMA_CONFIG") orelse try messages.beside(arena, init.io);
    const text = try std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20));
    const mode = try modes.parse(argument, try modes.configured(arena, text));
    if (mode == .client) return client.run(init);
    try server.run(init, text, if (mode == .standalone) client.run else null);
}
