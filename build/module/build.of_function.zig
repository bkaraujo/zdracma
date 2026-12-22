//! Build module: the rules about the size of a function, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_function <build.conf> <directory>...`; each rule reads its limit from that
//! file: `function_length` and `parameters`. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/function_length.zig"),
        @import("build/rules/parameters.zig"),
    });
}
