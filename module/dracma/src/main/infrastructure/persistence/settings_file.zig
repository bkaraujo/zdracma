//! The preferences of the device, in `settings.txt`: a `NAME=value` by line.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const domain = @import("domain/preferences/settings.zig");

const module_name: []const u8 = "dracma.infrastructure.persistence";
pub const file_name = "settings.txt";

/// What can't be understood is left at its default. `scratch` is an arena.
pub fn load(io: Io, dir: Io.Dir, scratch: Allocator) !domain.Settings {
    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "settings loading", .{});
    var result: domain.Settings = .{};
    const bytes = dir.readFileAlloc(io, file_name, scratch, .limited(1 << 16)) catch |err| switch (err) {
        error.FileNotFound => return result,
        else => return err,
    };
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |line| {
        const at = std.mem.findScalar(u8, line, '=') orelse continue;
        const setting = std.meta.stringToEnum(domain.Setting, line[0..at]) orelse continue;
        result.load(setting, line[at + 1 ..]);
    }
    return result;
}

pub fn save(io: Io, dir: Io.Dir, settings: *const domain.Settings) !void {
    var buffer: [256]u8 = undefined;
    var out: Io.Writer = .fixed(&buffer);
    for (std.enums.values(domain.Setting)) |setting| {
        const value = settings.values.get(setting) orelse continue;
        try out.print("{t}={d}\n", .{ setting, value });
    }

    const journals = @import("infrastructure/persistence/journal.zig");
    const file = try journals.replace(io, dir, file_name, &.{out.buffered()});
    file.close(io);
}
