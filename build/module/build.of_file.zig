//! Build module: the rules about a file and its structs, in a single pass over the sources.
//! `build.zig` finds it and runs it as `of_file <build.conf> <directory>...`; each rule reads its limit from that file:
//! `file_length`, `line_length`, `imports`, `fields` and `public_functions`. A non-zero exit fails the build.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const group = @import("build/tools/group.zig");
    try group.run(init, &.{
        @import("build/rules/file_length.zig"),
        @import("build/rules/line_length.zig"),
        @import("build/rules/imports.zig"),
        @import("build/rules/fields.zig"),
        @import("build/rules/public_functions.zig"),
    });
}
