//! `FileChannel`: writes the lines to a file, without the colors of the console (`dracma.log`). Opening empties it.
//!
//! On Linux the file is open to append: a second program started in the same directory empties it and goes on in it with
//! the first, each line whole, instead of the two writing over each other.
//!
//! The logger delivers one line at a time under its lock, so the channel keeps the end of the file and writes there.
//! Must not move while the logger holds `channel()`; close it after `logger.removeChannel`.

const std = @import("std");
const builtin = @import("builtin");

const log_channel = @import("logger/channel.zig");

pub const FileChannel = struct {
    io: std.Io,
    file: std.Io.File,
    /// Where the next line goes: the end of the file.
    end: u64,

    /// Creates `path` in `dir`, or empties it when it exists: each run starts a log of its own.
    pub fn open(io: std.Io, dir: std.Io.Dir, path: []const u8) !FileChannel {
        const file = try dir.createFile(io, path, .{});
        errdefer file.close(io);
        appending(file);
        return .{ .io = io, .file = file, .end = try file.length(io) };
    }

    pub fn close(self: *FileChannel) void {
        self.file.close(self.io);
    }

    pub fn channel(self: *FileChannel) log_channel.Channel {
        return .{ .context = self, .write_fn = &write };
    }
};

const capacity = 4096;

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
    const self: *FileChannel = @ptrCast(@alignCast(context));
    var buffer: [capacity]u8 = undefined;
    const text = plain(&buffer, line);
    self.file.writePositionalAll(self.io, text, self.end) catch return;
    self.end += text.len;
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
