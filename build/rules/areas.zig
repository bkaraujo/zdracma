//! Build rule: fails when a file is out of the areas of its project, so that a new directory does not start free of the
//! `layer` and `ban` lines. Run by `build.of_standards.zig`; `area = <project>/: <names>`, as in `layer`. A project with no
//! `area` line has no areas to keep.
const std = @import("std");

const conf = @import("build/tools/conf.zig");
const group = @import("build/tools/group.zig");
const paths = @import("build/tools/unit_path.zig");

/// The `area` lines of the project, as written.
pub const Context = []const []const u8;

pub fn read(arena: std.mem.Allocator, settings: conf.Conf) ![]const []const u8 {
    return settings.texts(arena, "area");
}

pub fn check(unit: *group.Unit, areas: []const []const u8) !usize {
    const path = try std.fmt.allocPrint(unit.arena, "{s}/{s}", .{ paths.projectOf(unit.root), unit.path });
    if (inside(areas, path)) return 0;
    std.debug.print("{s}/{s}:1: error: the file is in no `area` of build.conf\n", .{ unit.root, unit.path });
    return 1;
}

fn inside(areas: []const []const u8, path: []const u8) bool {
    var bound = false;
    for (areas) |area| {
        const colon = std.mem.indexOfScalar(u8, area, ':') orelse continue;
        if (!std.mem.startsWith(u8, path, area[0..colon])) continue;
        bound = true;
        if (paths.matches(area[colon + 1 ..], path)) return true;
    }
    return !bound;
}

test "keeps the files of a project in its areas" {
    const areas = [_][]const u8{"a/: a/main.zig a/domain/"};
    try std.testing.expect(inside(&areas, "a/main.zig"));
    try std.testing.expect(inside(&areas, "a/domain/x.zig"));
    try std.testing.expect(inside(&areas, "b/x.zig"));
    try std.testing.expect(!inside(&areas, "a/services/x.zig"));
}
