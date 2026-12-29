//! Build module: an AppImage of a directory, run by `zig build appimage` as
//! `appimage <sha256> <runtime> <AppDir> <output> [<link>=<target>]...`.
//! The AppImage is the type2 runtime of the AppImage project (a static executable that mounts, or extracts, the image
//! that follows it) with a squashfs image of `<AppDir>` right after it (`build/tools/squashfs.zig`). `<runtime>` is the
//! runtime's file, or its `https://` address to download; either way its SHA-256 must be `<sha256>`, so the build never
//! takes a runtime other than the one reviewed. Each `<link>=<target>` adds a symbolic link at the root of the image:
//! `AppRun`, what the runtime starts, is one. The files keep only whether they are executable.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 5) std.process.fatal("usage: {s} <sha256> <runtime> <AppDir> <output> [<link>=<target>]...", .{args[0]});

    const runtime = try readRuntime(init, args[2]);
    const sum = try hexOf(arena, runtime);
    if (!std.mem.eql(u8, sum, args[1])) std.process.fatal("{s}: SHA-256 {s}, not {s}", .{ args[2], sum, args[1] });

    const dir = try std.Io.Dir.cwd().openDir(io, args[3], .{ .iterate = true });
    defer dir.close(io);
    var root: std.ArrayList(squashfs.Node) = .empty;
    try root.appendSlice(arena, try directory.nodes(arena, io, dir));
    for (args[5..]) |link| {
        const equals = std.mem.indexOfScalar(u8, link, '=') orelse std.process.fatal("not <link>=<target>: {s}", .{link});
        try root.append(arena, .{ .name = link[0..equals], .kind = .{ .link = link[equals + 1 ..] } });
    }
    const filesystem = try squashfs.image(arena, root.items, 0);

    const output = try std.Io.Dir.cwd().createFile(io, args[4], .{ .permissions = .executable_file });
    defer output.close(io);
    var buffer: [64 * 1024]u8 = undefined;
    var writer = output.writer(io, &buffer);
    try writer.interface.writeAll(runtime);
    try writer.interface.writeAll(filesystem);
    try writer.interface.flush();
}

const directory = @import("build/tools/directory.zig");
const squashfs = @import("build/tools/squashfs.zig");

/// The runtime from its file, or downloaded when `where` is an `https://` address (through `HTTPS_PROXY` if set).
fn readRuntime(init: std.process.Init, where: []const u8) ![]const u8 {
    const arena = init.arena.allocator();
    const io = init.io;
    if (!std.mem.startsWith(u8, where, "https://")) return std.Io.Dir.cwd().readFileAlloc(io, where, arena, .limited(16 << 20));
    var client: std.http.Client = .{ .allocator = arena, .io = io };
    defer client.deinit();
    try client.initDefaultProxies(arena, init.environ_map);
    var body: std.Io.Writer.Allocating = .init(arena);
    const result = try client.fetch(.{ .location = .{ .url = where }, .response_writer = &body.writer });
    if (result.status != .ok) std.process.fatal("{s}: HTTP {d}", .{ where, @intFromEnum(result.status) });
    return body.written();
}

/// The SHA-256 of `bytes` in lowercase hexadecimal, as `sha256sum` writes it.
fn hexOf(arena: std.mem.Allocator, bytes: []const u8) ![]const u8 {
    var digest: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &digest, .{});
    return std.fmt.allocPrint(arena, "{x}", .{&digest});
}

test "the hash is written as sha256sum writes it" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    try std.testing.expectEqualStrings(
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
        try hexOf(arena_state.allocator(), "abc"),
    );
}
