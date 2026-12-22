//! Build rule: fails when a struct has more public functions than the limit.
//! Run by `build.of_file.zig`; its limit is `public_functions` of `build.conf`.
//! The structs are the declared ones and the file itself.
//! A `// public_functions: N` line in the comments above a struct, or opening a file, raises its limit to N.
const std = @import("std");

const group = @import("build/tools/group.zig");

pub const Context = u32;
pub const read = group.limit("public_functions");

pub fn check(unit: *group.Unit, limit: u32) !usize {
    var failures: usize = 0;
    const parsed = try unit.parsed();

    const containers = @import("build/tools/containers.zig");
    for (try containers.of(unit.arena, &parsed.tree, unit.text, "public_functions")) |found| {
        const maximum = found.allowed orelse limit;
        if (found.public_functions <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: struct has {d} public functions (limit {d})\n", .{
            unit.root, unit.path, found.line, found.public_functions, maximum,
        });
    }
    return failures;
}
