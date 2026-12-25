//! The only binary: `dracma [server|client|standalone]`; without the argument, `dracma.mode` of `application.yaml`.

const std = @import("std");
const builtin = @import("builtin");

const logger = @import("commons/logger.zig");
const FileChannel = @import("commons/logger/file_channel.zig").FileChannel;
const modes = @import("mode.zig");

/// The server needs libc and POSIX sockets; elsewhere, and in `zig build cross`, there is only the client.
const has_server = builtin.os.tag == .linux and !builtin.abi.isAndroid() and builtin.link_libc;

// coverage: off
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const argument: ?[]const u8 = if (args.len > 1) args[1] else null;
    logger.init(init.gpa);
    logger.useEnvironment(init.environ_map);
    defer logger.deinit();
    var file: ?FileChannel = null;
    openLog(init, &file);
    defer closeLog(&file);

    const client = @import("infrastructure/ui/run.zig");
    if (has_server) {
        try hosted(init, argument);
    } else {
        if (try modes.parse(argument, .client) != .client) return error.ServerUnsupported;
        // Without a configuration to read, the book of this device.
        const text = configuration(init) catch return client.run(init);
        try @import("client_mode.zig").run(init, text);
    }
}

/// `application.yaml`: the one `DRACMA_CONFIG` names, or the one beside the executable.
// coverage: off
fn configuration(init: std.process.Init) ![]const u8 {
    const arena = init.arena.allocator();

    const messages = @import("infrastructure/config/message_files.zig");
    const path = init.environ_map.get("DRACMA_CONFIG") orelse try messages.beside(arena, init.io);
    return std.Io.Dir.cwd().readFileAlloc(init.io, path, arena, .limited(1 << 20));
}

/// Where there is a server: the configuration says the mode and how to serve.
// coverage: off
fn hosted(init: std.process.Init, argument: ?[]const u8) !void {
    const arena = init.arena.allocator();
    const text = try configuration(init);
    const mode = try modes.parse(argument, try modes.configured(arena, text));
    if (mode == .client) return @import("client_mode.zig").run(init, text);
    if (mode == .standalone) return @import("standalone.zig").run(init, text);

    const server = @import("infrastructure/http/server/run.zig");
    try server.run(init, text, null);
}

/// The log goes to a file only, created anew at each run: `dracma.log` of the working directory, or the one
/// `DRACMA_LOG_FILE` names. Without the file (a read-only directory) the console stays, and `DRACMA_LOG_FILE=-` keeps
/// it, as the Docker images do (`docker logs`). `file` stays where it is while the logger holds it.
// coverage: off
fn openLog(init: std.process.Init, file: *?FileChannel) void {
    const path = init.environ_map.get("DRACMA_LOG_FILE") orelse "dracma.log";
    if (std.mem.eql(u8, path, "-")) return;
    file.* = FileChannel.open(init.io, std.Io.Dir.cwd(), path) catch return;
    if (file.*) |*opened| logger.setChannel(opened.channel());
}

// coverage: off
fn closeLog(file: *?FileChannel) void {
    const opened = &(file.* orelse return);
    logger.removeChannel(opened.channel());
    opened.close();
}
