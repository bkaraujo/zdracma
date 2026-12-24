const std = @import("std");

const file_channel = @import("logger/file_channel.zig");
const FileChannel = file_channel.FileChannel;

test "the colors of a line stay out of the file" {
    var buffer: [64]u8 = undefined;
    const text = file_channel.plain(&buffer, "10:00 \x1b[38;2;1;2;3mINFO   \x1b[0m scope - hi");
    try std.testing.expectEqualStrings("10:00 INFO    scope - hi\n", text);
}

test "a sequence cut at the end of the line, and a line too long, are tolerated" {
    var buffer: [8]u8 = undefined;
    try std.testing.expectEqualStrings("ab\n", file_channel.plain(&buffer, "ab\x1b[3"));
    try std.testing.expectEqualStrings("abcdefg\n", file_channel.plain(&buffer, "abcdefghij"));
}

test "opening empties the file, and the lines follow each other" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    try tmp.dir.writeFile(io, .{ .sub_path = "dracma.log", .data = "before\n" });
    var sink = try FileChannel.open(io, tmp.dir, "dracma.log");
    defer sink.close();
    sink.channel().write("one");
    sink.channel().write("\x1b[1mtwo\x1b[0m");
    const text = try tmp.dir.readFileAlloc(io, "dracma.log", std.testing.allocator, .limited(1024));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("one\ntwo\n", text);
}

test "a file that cannot be opened is an error" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    try std.testing.expectError(error.FileNotFound, FileChannel.open(std.testing.io, tmp.dir, "missing/dracma.log"));
}

test "two programs with the same file write their lines one after the other" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    var first = try FileChannel.open(io, tmp.dir, "dracma.log");
    defer first.close();
    first.channel().write("lost, the second empties it");
    var second = try FileChannel.open(io, tmp.dir, "dracma.log");
    defer second.close();
    second.channel().write("second");
    first.channel().write("first");
    second.channel().write("again");
    const text = try tmp.dir.readFileAlloc(io, "dracma.log", std.testing.allocator, .limited(1024));
    defer std.testing.allocator.free(text);
    try std.testing.expectEqualStrings("second\nfirst\nagain\n", text);
}
