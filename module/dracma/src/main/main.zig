//! The only binary: `dracma [server|client|standalone]`; without the argument, `dracma.mode` of `application.yaml`.

const std = @import("std");
const builtin = @import("builtin");

const logger = @import("commons/logger.zig");
const FileChannel = @import("commons/logger/file_channel.zig").FileChannel;
const modes = @import("mode.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma";

/// The server needs libc and POSIX sockets; elsewhere, and in `zig build cross`, there is only the client.
const has_server = builtin.os.tag == .linux and !builtin.abi.isAndroid() and builtin.link_libc;

// coverage: off
pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    const argument: ?[]const u8 = if (args.len > 1) args[1] else null;
    // Before the log, whose file has the name of the mode.
    const start = try choose(init, argument);
    logger.init(init.gpa);
    logger.useEnvironment(init.environ_map);
    defer logger.deinit();
    var file: ?FileChannel = null;
    openLog(init, start.mode, &file);
    defer closeLog(&file);

    // Without a configuration to read, the book of this device.
    const text = start.text orelse return @import("infrastructure/ui/run.zig").run(init);
    if (start.mode == .client) return @import("client_mode.zig").run(init, text);
    if (has_server) {
        if (start.mode == .standalone) return @import("standalone.zig").run(init, text);
        try @import("infrastructure/http/server/run.zig").run(init, text, null);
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

/// What is known before the log opens: the mode and the configuration, in the arena of the process.
const Start = struct {
    mode: modes.Mode,
    /// `application.yaml`; null only in a client that could not read it.
    text: ?[]const u8,
};

/// Where there is a server the configuration is required and says the mode; elsewhere there is only the client.
// coverage: off
fn choose(init: std.process.Init, argument: ?[]const u8) !Start {
    if (!has_server) {
        if (try modes.parse(argument, .client) != .client) return error.ServerUnsupported;
        return .{ .mode = .client, .text = configuration(init) catch null };
    }
    const text = try configuration(init);
    return .{ .mode = try modes.parse(argument, try modes.configured(init.arena.allocator(), text)), .text = text };
}

/// The log goes to a file only, created anew at each run: the one `modes.logName` gives, in the working directory, or
/// the one `DRACMA_LOG_FILE` names. Without the file (a read-only directory) the console stays, and `DRACMA_LOG_FILE=-`
/// keeps it, as the Docker images do (`docker logs`). `file` stays where it is while the logger holds it.
// coverage: off
fn openLog(init: std.process.Init, mode: modes.Mode, file: *?FileChannel) void {
    const core = @import("commons/logger/core.zig");
    var stamp: [core.timestamp_length]u8 = undefined;
    const moment = core.formatMoment(std.Io.Clock.real.now(init.io).toSeconds(), 0, &stamp);
    const name = modes.logName(init.arena.allocator(), mode, moment) catch return;
    const path = init.environ_map.get("DRACMA_LOG_FILE") orelse name;
    if (std.mem.eql(u8, path, "-")) return;
    file.* = FileChannel.open(init.io, std.Io.Dir.cwd(), path) catch return;
    const opened = &(file.* orelse return);
    logger.setChannel(opened.channel());
    logger.debug(module_name, "log file opened", .{});
}

// coverage: off
fn closeLog(file: *?FileChannel) void {
    const opened = &(file.* orelse return);
    logger.removeChannel(opened.channel());
    opened.close();
}
