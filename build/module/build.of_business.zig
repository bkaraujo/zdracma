//! Build module: the business rules the build can read (`docs/PADROES.md`): `limits` (the limits the domain declares),
//! `dumb_screen` (screens that decide or sum) and `code_paths` (the paths the documents of the features tell).
//! `build.zig` finds it and runs it as `of_business <build.conf> <directory>...`. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/limits.zig"),
        @import("build/rules/dumb_screen.zig"),
        @import("build/rules/code_paths.zig"),
    });
}
