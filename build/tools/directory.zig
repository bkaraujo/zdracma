//! The files of a directory as the nodes of `build/tools/squashfs.zig`, read by the packers of the build
//! (`build/module/appimage.zig`, `build/module/docker.zig`): files with their contents and whether they are
//! executable, directories and symbolic links.
const std = @import("std");

const squashfs = @import("build/tools/squashfs.zig");

/// The nodes of everything in `dir`: files with their contents, directories and symbolic links.
pub fn nodes(arena: std.mem.Allocator, io: std.Io, dir: std.Io.Dir) ![]squashfs.Node {
    var list: std.ArrayList(squashfs.Node) = .empty;
    var items = dir.iterate();
    while (try items.next(io)) |item| {
        const name = try arena.dupe(u8, item.name);
        switch (item.kind) {
            .directory => {
                const sub = try dir.openDir(io, item.name, .{ .iterate = true });
                defer sub.close(io);
                try list.append(arena, .{ .name = name, .kind = .{ .directory = try nodes(arena, io, sub) } });
            },
            .sym_link => {
                var buffer: [std.fs.max_path_bytes]u8 = undefined;
                const target = try dir.readLink(io, item.name, &buffer);
                try list.append(arena, .{ .name = name, .kind = .{ .link = try arena.dupe(u8, buffer[0..target]) } });
            },
            .file => {
                const stat = try dir.statFile(io, item.name, .{});
                const data = try dir.readFileAlloc(io, item.name, arena, .unlimited);
                const executable = stat.permissions.toMode() & 0o111 != 0;
                try list.append(arena, .{ .name = name, .kind = .{ .file = .{ .data = data, .executable = executable } } });
            },
            else => std.process.fatal("{s}: neither a file, a directory nor a link", .{item.name}),
        }
    }
    return list.items;
}

test "the tree of a directory keeps what is executable and the links" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{ .iterate = true });
    defer tmp.cleanup();
    try tmp.dir.createDirPath(io, "usr/bin");
    try tmp.dir.writeFile(io, .{ .sub_path = "usr/bin/dracma", .data = "binary", .flags = .{ .permissions = .executable_file } });
    try tmp.dir.writeFile(io, .{ .sub_path = "dracma.desktop", .data = "[Desktop Entry]\n" });
    try tmp.dir.symLink(io, "usr/bin/dracma", "AppRun", .{});

    const found = try nodes(arena, io, tmp.dir);
    std.mem.sort(squashfs.Node, found, {}, struct {
        fn less(_: void, a: squashfs.Node, b: squashfs.Node) bool {
            return std.mem.lessThan(u8, a.name, b.name);
        }
    }.less);
    try std.testing.expectEqual(@as(usize, 3), found.len);
    try std.testing.expectEqualStrings("usr/bin/dracma", found[0].kind.link);
    try std.testing.expectEqualStrings("[Desktop Entry]\n", found[1].kind.file.data);
    try std.testing.expect(!found[1].kind.file.executable);
    const bin = found[2].kind.directory[0];
    try std.testing.expectEqualStrings("bin", bin.name);
    try std.testing.expect(bin.kind.directory[0].kind.file.executable);
}
