//! Reads the messages of the business from the directory `application.yaml` says, at run time.
const std = @import("std");

const i18n = @import("commons/i18n.zig");

/// The configuration file, beside the binary.
pub const configuration = "application.yaml";

/// The messages of the directory that `config`, or else the `application.yaml` beside the binary, gives in
/// `dracma.i18n.directory`; a relative one is relative to that file.
pub fn load(a: std.mem.Allocator, io: std.Io, config: ?[]const u8) !i18n.Catalog {
    var arena: std.heap.ArenaAllocator = .init(a);
    defer arena.deinit();
    const path = config orelse try beside(arena.allocator(), io);
    const text = try std.Io.Dir.cwd().readFileAlloc(io, path, arena.allocator(), .limited(1 << 20));
    const directory = try directoryOf(arena.allocator(), text);
    const full = try std.fs.path.resolve(arena.allocator(), &.{ std.fs.path.dirname(path) orelse ".", directory });
    const dir = try std.Io.Dir.cwd().openDir(io, full, .{});
    defer dir.close(io);
    return i18n.Catalog.load(a, io, dir);
}

/// `dracma.i18n.directory` of the configuration `text`.
pub fn directoryOf(arena: std.mem.Allocator, text: []const u8) ![]const u8 {
    const yaml = @import("commons/lang/yaml.zig");
    const document = try yaml.parse(arena, text) orelse return error.MissingDirectory;
    const root = document.get("dracma") orelse return error.MissingDirectory;
    const section = root.get("i18n") orelse return error.MissingDirectory;
    const directory = section.get("directory") orelse return error.MissingDirectory;
    if (directory != .string) return error.MissingDirectory;
    return directory.string;
}

/// The path of the `application.yaml` beside the binary.
pub fn beside(arena: std.mem.Allocator, io: std.Io) ![]const u8 {
    const bin = try std.process.executableDirPathAlloc(io, arena);
    return std.fs.path.join(arena, &.{ bin, configuration });
}
