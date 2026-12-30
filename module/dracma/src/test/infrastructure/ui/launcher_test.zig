//! The `.desktop` file and the icon the desktop finds the app by.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const launcher = @import("infrastructure/ui/platform/linux/launcher.zig");

test "the data directory: XDG_DATA_HOME when absolute, else under HOME, else none" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try equalStrings("/data", (try launcher.dataHome(a, "/data", "/home/ana")).?);
    try equalStrings("/home/ana/.local/share", (try launcher.dataHome(a, "data", "/home/ana")).?);
    try equalStrings("/home/ana/.local/share", (try launcher.dataHome(a, null, "/home/ana")).?);
    try equal(@as(?[]const u8, null), try launcher.dataHome(a, "", ""));
    try equal(@as(?[]const u8, null), try launcher.dataHome(a, null, null));
}

test "the AppImage is opened again by its own file, and only when the program runs from it" {
    const inside = "/tmp/.mount_a/usr/bin/dracma";
    try equalStrings("/opt/d.AppImage", launcher.programPath(inside, "/opt/d.AppImage", "/tmp/.mount_a"));
    try equalStrings("/opt/dracma", launcher.programPath("/opt/dracma", "/opt/other.AppImage", "/tmp/.mount_b"));
    try equalStrings(inside, launcher.programPath(inside, null, null));
    try equalStrings(inside, launcher.programPath(inside, "/opt/d.AppImage", null));
    try equalStrings(inside, launcher.programPath(inside, "/opt/d.AppImage", ""));
}

test "the entry opens the program again, in the mode it was in, with the icon by its path" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try equalStrings(
        \\[Desktop Entry]
        \\Type=Application
        \\Name=Dracma
        \\Comment=Finanças pessoais
        \\Categories=Office;Finance;
        \\Terminal=false
        \\StartupWMClass=br.comunidade.dracma
        \\Icon=/data/icon.png
        \\TryExec=/opt/my apps/dracma
        \\Path=/opt/my apps
        \\Exec="/opt/my apps/dracma" "client"
        \\
    , try launcher.entry(arena.allocator(), .{ .path = "/opt/my apps/dracma", .mode = "client" }, "/data/icon.png"));
}

test "what Exec gives a meaning to is escaped; a path that breaks the line is refused" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const text = try launcher.entry(a, .{ .path = "/a$\"`\\%/dracma" }, "/i.png");
    try expect(std.mem.endsWith(u8, text,
        \\TryExec=/a$"`\\%/dracma
        \\Path=/a$"`\\%
        \\Exec="/a\\$\\"\\`\\\\%%/dracma"
        \\
    ));
    try std.testing.expectError(error.InvalidPath, launcher.entry(a, .{ .path = "/a\nb" }, "/i.png"));
    try std.testing.expectError(error.InvalidPath, launcher.entry(a, .{ .path = "/a", .mode = "x\n" }, "/i.png"));
    try expect(std.mem.indexOf(u8, try launcher.entry(a, .{ .path = "/" }, "/i.png"), "\nPath=/\n") != null);
}

test "the files are written once, and again only when they changed" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try expect(try launcher.install(io, a, tmp.dir, "/data", .{ .path = "/opt/dracma" }));
    try expect(!try launcher.install(io, a, tmp.dir, "/data", .{ .path = "/opt/dracma" }));
    try expect(try launcher.install(io, a, tmp.dir, "/data", .{ .path = "/usr/bin/dracma" }));
    const text = try tmp.dir.readFileAlloc(io, launcher.entry_file, a, .limited(4096));
    try expect(std.mem.indexOf(u8, text, "\nExec=\"/usr/bin/dracma\"\n") != null);
    try expect(std.mem.indexOf(u8, text, "\nIcon=/data/" ++ launcher.icon_file ++ "\n") != null);
    try tmp.dir.writeFile(io, .{ .sub_path = launcher.icon_file, .data = "old" });
    try expect(try launcher.install(io, a, tmp.dir, "/data", .{ .path = "/usr/bin/dracma" }));
    try std.testing.expectEqualSlices(u8, launcher.icon, try tmp.dir.readFileAlloc(io, launcher.icon_file, a, .limited(1 << 20)));
}

test "the icon is a PNG of 256 by 256" {
    try equalStrings("\x89PNG\r\n\x1a\n", launcher.icon[0..8]);
    try equal(@as(u32, 256), std.mem.readInt(u32, launcher.icon[16..20], .big));
    try equal(@as(u32, 256), std.mem.readInt(u32, launcher.icon[20..24], .big));
}
