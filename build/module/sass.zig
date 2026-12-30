//! Build module: the CSS of a sheet in SCSS or Sass, run for each one of the web client as `sass <directory> <name> <output>`.
//! `<name>` is the sheet in the directory (`app.scss`); the ones it uses are read from there too. An error of the sheet
//! fails the build with its file and line. The compiler is that of the application: `module/commons/src/main/lang/scss.zig`.
const std = @import("std");

const scss = @import("module/commons/src/main/lang/scss.zig");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 4) std.process.fatal("usage: {s} <directory> <name> <output>", .{args[0]});
    const dir = try std.Io.Dir.cwd().openDir(io, args[1], .{});
    defer dir.close(io);

    var position: scss.Position = .{};
    const text = compiled(arena, .{ .dir = dir, .io = io }, args[2], &position) catch |err| {
        std.process.fatal("{s}/{s}:{d}: {t}", .{ args[1], if (position.file.len > 0) position.file else args[2], position.line, err });
    };
    try std.Io.Dir.cwd().writeFile(io, .{ .sub_path = args[3], .data = text });
}

/// Where `read` finds the sheets: the context of the `scss.Source`.
const Directory = struct { dir: std.Io.Dir, io: std.Io };

fn compiled(arena: std.mem.Allocator, from: Directory, name: []const u8, position: *scss.Position) ![]const u8 {
    var directory = from;
    const source: scss.Source = .{ .context = &directory, .call = read };
    const text = try source.read(arena, name) orelse return error.FileNotFound;
    return scss.compile(arena, source, name, text, position);
}

fn read(context: *anyopaque, arena: std.mem.Allocator, name: []const u8) anyerror!?[]const u8 {
    const from: *Directory = @ptrCast(@alignCast(context));
    return from.dir.readFileAlloc(from.io, name, arena, .limited(16 << 20)) catch |err| if (err == error.FileNotFound) null else err;
}

test "a sheet with the ones it uses; an error says where" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const io = std.testing.io;
    var arena = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena.deinit();
    try tmp.dir.writeFile(io, .{ .sub_path = "app.scss", .data = "@use 'look';\na { b: look.$gap * 2; }" });
    try tmp.dir.writeFile(io, .{ .sub_path = "_look.scss", .data = "$gap: 4px;" });
    const from: Directory = .{ .dir = tmp.dir, .io = io };
    var position: scss.Position = .{};
    try std.testing.expectEqualStrings("a {\n    b: 8px;\n}\n", try compiled(arena.allocator(), from, "app.scss", &position));
    try std.testing.expectError(error.FileNotFound, compiled(arena.allocator(), from, "other.scss", &position));

    try tmp.dir.writeFile(io, .{ .sub_path = "_look.scss", .data = "\n$gap: $none;" });
    try std.testing.expectError(error.UnknownVariable, compiled(arena.allocator(), from, "app.scss", &position));
    try std.testing.expectEqualStrings("_look.scss", position.file);
    try std.testing.expectEqual(@as(usize, 2), position.line);
}
