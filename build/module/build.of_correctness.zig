//! Build module: the rules about code that leaks or aborts, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_correctness <build.conf> <directory>...`; each rule reads its limit from
//! that file: `errdefer` (with the `arenas` lines) and `unwraps`. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/errdefer.zig"),
        @import("build/rules/unwraps.zig"),
    });
}
