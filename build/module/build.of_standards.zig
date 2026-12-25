//! Build module: the rules of `docs/PADROES.md` that are not about size nor imports, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_standards <build.conf> <directory>...`: `banned` (the `ban` lines),
//! `log_scope`, `areas` (the `area` lines) and `exceptions`. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/banned.zig"),
        @import("build/rules/log_scope.zig"),
        @import("build/rules/areas.zig"),
        @import("build/rules/exceptions.zig"),
    });
}
