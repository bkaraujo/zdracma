//! Build module: the rules about what a file imports, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_architecture <build.conf> <directory>... -- <build directory>...`:
//! `layers` (the `layer` lines of that file) looks only at the first ones; `absolute_imports` at all of them,
//! the code of the build itself included. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/layers.zig"),
        @import("build/rules/absolute_imports.zig"),
    });
}
