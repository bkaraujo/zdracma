//! Build rule: fails when a file has more lines than the limit.
//! Run by `build.of_file.zig`; its limit is `file_length` of `build.conf`.
//! Every line counts. A `// file_length: N` line in the comments that open a file raises its limit to N.
const std = @import("std");

const group = @import("build/tools/group.zig");

/// The lines of a file; `allowed` is the limit in the comments that open it, null when they give none.
pub const File = struct { length: u32, allowed: ?u32 };

pub const Context = u32;
pub const read = group.limit("file_length");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    const found = measure(unit.text);
    const maximum = found.allowed orelse limit;
    if (found.length <= maximum) return 0;
    std.debug.print("{s}/{s}:1: error: file has {d} lines (limit {d})\n", .{ unit.root, unit.path, found.length, maximum });
    return 1;
}

pub fn measure(text: []const u8) File {
    const source = @import("build/tools/source.zig");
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
