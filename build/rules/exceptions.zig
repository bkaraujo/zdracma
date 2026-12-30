//! Build rule: fails when a project has more exception comments (`// coverage: off`, `// <limit>: N`) than
//! `exceptions` of its `build.conf`, so that a new one is a change of that file too, seen in review.
//! Run by `build.of_standards.zig`.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");

/// The count goes on over the files of a project.
pub const Context = struct { limit: u32, found: *u32 };

/// What a comment has before `: N` to count as an exception; the other comments with a number are free.
const keys = [_][]const u8{
    "complexity", "cognitive", "function_length", "file_length", "imports",
    "fields",     "public_functions", "parameters", "unwraps",   "errdefer",
    "nesting",    "line_length",
};

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) !Context {
    const found = try arena.create(u32);
    found.* = 0;
    return .{ .limit = settings.number("exceptions"), .found = found };
}

pub fn check(unit: *group.Unit, context: Context) !usize {
    var lines = std.mem.splitScalar(u8, unit.text, '\n');
    var number: usize = 0;
    var failures: usize = 0;
    while (lines.next()) |text| {
        number += 1;
        if (!exception(text)) continue;
        context.found.* += 1;
        if (context.found.* <= context.limit) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: exception number {d} of the project; `exceptions` of its build.conf allows {d}\n", .{
            unit.root, unit.path, number, context.found.*, context.limit,
        });
    }
    return failures;
}

fn exception(line: []const u8) bool {
    const text = std.mem.trim(u8, line, " \t\r");
    if (!std.mem.startsWith(u8, text, "// ")) return false;
    const rest = text["// ".len..];
    if (std.mem.startsWith(u8, rest, "coverage: off")) return true;
    const colon = std.mem.indexOf(u8, rest, ": ") orelse return false;
    const value = rest[colon + 2 ..];
    if (value.len == 0 or !std.ascii.isDigit(value[0])) return false;
    for (keys) |key| {
        if (std.mem.eql(u8, key, rest[0..colon])) return true;
    }
    return false;
}

test "tells an exception from a comment" {
    try std.testing.expect(exception("    // coverage: off"));
    try std.testing.expect(exception("// imports: 12"));
    try std.testing.expect(!exception("// imports: see below"));
    try std.testing.expect(!exception("/// note: 3"));
}
