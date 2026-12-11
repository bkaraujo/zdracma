//! Build module: fails when a file has more lines than the limit.
//! `build.zig` finds it and runs it as `file_length <build.conf> <directory>...`; its limit is `file_length` of that file.
//! Every line counts. A `// file_length: N` line in the comments that open a file raises its limit to N.
const std = @import("std");
const source = @import("build/tools/source.zig");

pub const File = struct { length: u32, allowed: ?u32 };

pub fn main(init: std.process.Init) !void {
    try source.run(init, "file_length", report);
}

fn report(_: std.mem.Allocator, file: source.File, limit: u32) !usize {
    const found = measure(file.text);
    const maximum = found.allowed orelse limit;
    if (found.length <= maximum) return 0;
    std.debug.print("{s}/{s}:1: error: file has {d} lines (limit {d})\n", .{ file.root, file.path, found.length, maximum });
    return 1;
}

pub fn measure(text: []const u8) File {
    var result: File = .{ .length = 0, .allowed = source.opening(text, "file_length") };
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        // After the last line ending there is no other line.
        if (line.len == 0 and lines.peek() == null) break;
        result.length += 1;
    }
    return result;
}

test "counts every line and reads the allowance of the opening comments" {
    const found = measure("//! Doc.\n// file_length: 900\n\nconst a = 0;\n// file_length: 1\n");
    try std.testing.expectEqual(5, found.length);
    try std.testing.expectEqual(900, found.allowed);
    try std.testing.expectEqual(1, measure("a").length);
    try std.testing.expectEqual(0, measure("").length);
}
