//! Build module: the rules about the complexity of a function, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_complexity <build.conf> <directory>...`; each rule reads its limit from that
//! file: `complexity` (cyclomatic), `cognitive` and `nesting`. The last two share the control flow of each file.
//! A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/cyclomatic.zig"),
        @import("build/rules/cognitive.zig"),
        @import("build/rules/nesting.zig"),
    });
}
