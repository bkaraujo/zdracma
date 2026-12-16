//! Build module: fails when a struct has more fields than the limit.
//! `build.zig` finds it and runs it as `fields <build.conf> <directory>...`; its limit is `fields` of that file.
//! The structs are the declared ones and the file itself.
//! A `// fields: N` line in the comments above a struct, or opening a file, raises its limit to N.
const std = @import("std");
const source = @import("build/tools/source.zig");

pub fn main(init: std.process.Init) !void {
    try source.run(init, "fields", report);
}

fn report(arena: std.mem.Allocator, file: source.File, limit: u32) !usize {
    var failures: usize = 0;

    const containers = @import("build/tools/containers.zig");
    for (try containers.measure(arena, file.text, "fields")) |found| {
        const maximum = found.allowed orelse limit;
        if (found.fields <= maximum) continue;
        failures += 1;
        std.debug.print("{s}/{s}:{d}: error: struct has {d} fields (limit {d})\n", .{
            file.root, file.path, found.line, found.fields, maximum,
        });
    }
    return failures;
}
