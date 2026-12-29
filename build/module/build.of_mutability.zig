//! Build module: a variable that is never mutated must be `const`.
//! `build.zig` finds it and runs it as `of_mutability <build.conf> <directory>...`, over the code, the tests and the
//! benches of the projects and over the build itself. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{@import("build/rules/never_mutated.zig")});
}
