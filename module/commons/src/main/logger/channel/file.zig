//! The functions of `FileChannel`, which writes the lines to a file, without the colors of the console. Opening empties it.
//!
//! On Linux the file is open to append: a second program started in the same directory empties it and goes on in it with
//! the first, each line whole, instead of the two writing over each other.
//!
//! The lines go by plain `write`, never positional: the `pwrite` of musl asks the kernel to ignore the append flag.

const std = @import("std");
const builtin = @import("builtin");

const types = @import("logger/channel/types.zig");

/// Bytes of the longest line written, its line feed included; the rest of a longer one is cut.
const capacity = 4096;

/// Creates `path` in `dir`, or empties it when it exists: each run starts a log of its own.
pub fn open(io: std.Io, dir: std.Io.Dir, path: []const u8) !types.FileChannel {
    const file = try dir.createFile(io, path, .{});
    errdefer file.close(io);
    appending(file);
    return .{ .io = io, .file = file };
}

pub fn close(self: *types.FileChannel) void {
    self.file.close(self.io);
}

/// The channel to give to the logger; `self` must not move while the logger holds it.
pub fn channel(self: *types.FileChannel) types.Channel {
    return .{ .context = self, .write_fn = &write };
}

/// Every write goes to the end of the file, whatever the position it asks for.
// coverage: off
fn appending(file: std.Io.File) void {
    if (builtin.os.tag != .linux) return;
    const linux = std.os.linux;
    const flags = linux.fcntl(file.handle, linux.F.GETFL, 0);
    if (linux.errno(flags) != .SUCCESS) return;
    const append: u32 = @bitCast(linux.O{ .APPEND = true });
    _ = linux.fcntl(file.handle, linux.F.SETFL, flags | append);
}

/// A line that cannot be written is dropped: the log must not fail the program.
// coverage: off
fn write(context: ?*anyopaque, line: []const u8) void {
    const self: *types.FileChannel = @ptrCast(@alignCast(context));
    var buffer: [capacity]u8 = undefined;
    const text = plain(&buffer, line);
    self.file.writeStreamingAll(self.io, text) catch return;
}

/// `line` without its color sequences (`ESC [ ... m`), and a line feed; what does not fit in `buffer` is cut.
pub fn plain(buffer: []u8, line: []const u8) []const u8 {
    var length: usize = 0;
    var index: usize = 0;
    while (index < line.len and length < buffer.len - 1) {
        if (line[index] == 0x1b) {
            index = skipSequence(line, index);
            continue;
        }
        buffer[length] = line[index];
        length += 1;
        index += 1;
    }
    buffer[length] = '\n';
    return buffer[0 .. length + 1];
}

/// The index after the sequence that starts at `from` (up to its final letter, or the end of the line).
fn skipSequence(line: []const u8, from: usize) usize {
    var index = from + 1;
    while (index < line.len and !std.ascii.isAlphabetic(line[index])) index += 1;
    return @min(index + 1, line.len);
}
