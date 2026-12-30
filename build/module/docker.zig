//! Build module: the Docker image of a directory, run by `zig build docker` as
//! `docker <output> <name> <cpu> <root> <prefix> [<option>]...`.
//! The files of `<root>` go under `/<prefix>` of the image's one layer, which has nothing else (no shell, no libc):
//! the binary of `zig build musl` needs nothing more. The image is the archive of `build/tools/oci.zig`, which
//! `docker load` and `podman load` read; `<name>` is `<repository>:<tag>` and `<cpu>` is Zig's (`x86_64`, `aarch64`).
//! The options say what the image runs: `--entrypoint=<path>`, `--cmd=<argument>` (repeated, in order),
//! `--env=<KEY>=<value>`, `--user=<uid>:<gid>`, `--workdir=<path>`, `--port=<tcp>` and `--dir=<path>:<octal mode>` for
//! an empty directory more, such as `/tmp` writable by all (`--dir=/tmp:1777`).
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len < 6) std.process.fatal("usage: {s} <output> <name> <cpu> <root> <prefix> [<option>]...", .{args[0]});

    const architecture = oci.architecture(args[3]) orelse std.process.fatal("no image for the CPU {s}", .{args[3]});
    var entries: std.ArrayList(oci.Entry) = .empty;
    const root = try std.Io.Dir.cwd().openDir(io, args[4], .{ .iterate = true });
    defer root.close(io);
    try oci.fromNodes(arena, &entries, std.mem.trim(u8, args[5], "/"), try directory.nodes(arena, io, root));
    const image = parse(arena, args[2], architecture, args[6..], &entries) catch |err| std.process.fatal("{t}", .{err});
    const bytes = try oci.archive(arena, image, entries.items);

    const output = try std.Io.Dir.cwd().createFile(io, args[1], .{});
    defer output.close(io);
    var buffer: [64 * 1024]u8 = undefined;
    var writer = output.writer(io, &buffer);
    try writer.interface.writeAll(bytes);
    try writer.interface.flush();
}

const directory = @import("build/tools/directory.zig");
const oci = @import("build/tools/oci.zig");

/// What is refused in the options of the command line; its name is the message the build fails with.
const Error = error{ UnknownOption, NoEntrypoint, InvalidPort, InvalidDirectory };

/// The image of the options; the directories of `--dir` are added to `entries`.
fn parse(arena: std.mem.Allocator, name: []const u8, architecture: []const u8, options: []const []const u8, entries: *std.ArrayList(oci.Entry)) !oci.Image {
    var image: oci.Image = .{ .name = name, .architecture = architecture, .entrypoint = &.{} };
    var cmd: std.ArrayList([]const u8) = .empty;
    var env: std.ArrayList([]const u8) = .empty;
    var ports: std.ArrayList(u16) = .empty;
    for (options) |option| {
        const equals = std.mem.findScalar(u8, option, '=') orelse return error.UnknownOption;
        const key = option[0..equals];
        const value = option[equals + 1 ..];
        if (std.mem.eql(u8, key, "--entrypoint")) {
            image.entrypoint = try arena.dupe([]const u8, &.{value});
        } else if (std.mem.eql(u8, key, "--cmd")) {
            try cmd.append(arena, value);
        } else if (std.mem.eql(u8, key, "--env")) {
            try env.append(arena, value);
        } else if (std.mem.eql(u8, key, "--user")) {
            image.user = value;
        } else if (std.mem.eql(u8, key, "--workdir")) {
            image.workdir = value;
        } else if (std.mem.eql(u8, key, "--port")) {
            try ports.append(arena, std.fmt.parseInt(u16, value, 10) catch return error.InvalidPort);
        } else if (std.mem.eql(u8, key, "--dir")) {
            try entries.append(arena, try emptyDirectory(value));
        } else return error.UnknownOption;
    }
    if (image.entrypoint.len == 0) return error.NoEntrypoint;
    image.cmd = cmd.items;
    image.env = env.items;
    image.ports = ports.items;
    return image;
}

/// `<path>:<octal mode>` as a directory of root.
fn emptyDirectory(value: []const u8) Error!oci.Entry {
    const colon = std.mem.findScalarLast(u8, value, ':') orelse return error.InvalidDirectory;
    const path = std.mem.trim(u8, value[0..colon], "/");
    if (path.len == 0) return error.InvalidDirectory;
    const mode = std.fmt.parseInt(u32, value[colon + 1 ..], 8) catch return error.InvalidDirectory;
    return .{ .path = path, .mode = mode, .kind = .directory };
}

test "the options make the image and the directories it adds" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var entries: std.ArrayList(oci.Entry) = .empty;
    const image = try parse(arena, "dracma-server:latest", "amd64", &.{
        "--entrypoint=/opt/dracma/dracma", "--cmd=server", "--env=HOME=/tmp", "--user=65532:65532",
        "--workdir=/opt/dracma",           "--port=5000",  "--dir=/tmp:1777",
    }, &entries);
    try std.testing.expectEqualStrings("/opt/dracma/dracma", image.entrypoint[0]);
    try std.testing.expectEqualStrings("server", image.cmd[0]);
    try std.testing.expectEqualStrings("HOME=/tmp", image.env[0]);
    try std.testing.expectEqualStrings("65532:65532", image.user);
    try std.testing.expectEqualStrings("/opt/dracma", image.workdir);
    try std.testing.expectEqual(5000, image.ports[0]);
    try std.testing.expectEqualStrings("tmp", entries.items[0].path);
    try std.testing.expectEqual(0o1777, entries.items[0].mode);
}

test "an option the module does not know, a bad port or directory, or no entrypoint is refused" {
    var arena_state: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var entries: std.ArrayList(oci.Entry) = .empty;
    const refused = [_]struct { options: []const []const u8, err: anyerror }{
        .{ .options = &.{"--entrypoint"}, .err = error.UnknownOption },
        .{ .options = &.{"--volume=/data"}, .err = error.UnknownOption },
        .{ .options = &.{"--port=http"}, .err = error.InvalidPort },
        .{ .options = &.{"--dir=/tmp"}, .err = error.InvalidDirectory },
        .{ .options = &.{"--dir=/:755"}, .err = error.InvalidDirectory },
        .{ .options = &.{"--dir=/tmp:rwx"}, .err = error.InvalidDirectory },
        .{ .options = &.{"--cmd=server"}, .err = error.NoEntrypoint },
    };
    for (refused) |case| try std.testing.expectError(case.err, parse(arena, "x", "amd64", case.options, &entries));
}
