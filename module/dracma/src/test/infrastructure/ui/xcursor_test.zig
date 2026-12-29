const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const cursors = @import("infrastructure/ui/platform/linux/cursor.zig");
const Shape = cursors.Shape;
const xcursor = @import("infrastructure/ui/platform/linux/xcursor.zig");

/// An image of a file: its nominal size, its sides, its hot spot and the color of all its pixels.
const Entry = struct { size: u32, width: u32 = 2, height: u32 = 2, hot: [2]u32 = .{ 0, 0 }, color: u32 = 1 };

fn put(list: *std.ArrayList(u8), a: std.mem.Allocator, words: []const u32) !void {
    for (words) |value| try list.appendSlice(a, std.mem.asBytes(&std.mem.nativeToLittle(u32, value)));
}

/// A file of `entries`, after a table entry of another kind.
fn file(a: std.mem.Allocator, entries: []const Entry) ![]u8 {
    var list: std.ArrayList(u8) = .empty;
    const count: u32 = @intCast(entries.len + 1);
    try put(&list, a, &.{ 0x72756358, 16, 0x10000, count });
    try put(&list, a, &.{ 0xfffe0001, 1, 0 });
    var position: u32 = 16 + count * 12;
    for (entries) |entry| {
        try put(&list, a, &.{ 0xfffd0002, entry.size, position });
        position += 36 + entry.width * entry.height * 4;
    }
    for (entries) |entry| {
        try put(&list, a, &.{ 36, 0xfffd0002, entry.size, 1, entry.width, entry.height, entry.hot[0], entry.hot[1], 50 });
        for (0..entry.width * entry.height) |_| try put(&list, a, &.{entry.color});
    }
    return list.items;
}

test "the image of the size nearest the one asked is taken, the first of equals, its hot spot inside it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const bytes = try file(a, &.{ .{ .size = 24, .color = 1 }, .{ .size = 32, .width = 3, .height = 1, .hot = .{ 9, 9 }, .color = 2 }, .{ .size = 32, .color = 3 } });
    const near = (try xcursor.parse(a, bytes, 30)).?;
    try equal(@as(u32, 3), near.width);
    try equal([2]u32{ 2, 0 }, near.hot);
    try equal(@as(u32, 2), near.pixels[2]);
    try equal(@as(u32, 1), (try xcursor.parse(a, bytes, 10)).?.pixels[0]);
}

test "a file that is not a theme's, or is cut short or broken, has no image" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const good = try file(a, &.{.{ .size = 24 }});
    try equal(@as(?cursors.Image, null), try xcursor.parse(a, good[0..10], 24));
    const other = try a.dupe(u8, good);
    other[0] = 'Y';
    try equal(@as(?cursors.Image, null), try xcursor.parse(a, other, 24));
    // Cut in the table: at an entry's kind, its size and where it is; then in the header of the image and its pixels.
    for ([_]usize{ 28, 32, 36, 44, 80, good.len - 1 }) |end| try equal(@as(?cursors.Image, null), try xcursor.parse(a, good[0..end], 24));
    try equal(@as(?cursors.Image, null), try xcursor.parse(a, try file(a, &.{}), 24));
    const sides = [_][2]u32{ .{ 0, 1 }, .{ 1, 0 }, .{ 0x8000, 1 }, .{ 1, 0x8000 } };
    for (sides) |side| {
        const broken = try file(a, &.{.{ .size = 24, .width = 1, .height = 1 }});
        std.mem.writeInt(u32, broken[40 + 16 ..][0..4], side[0], .little);
        std.mem.writeInt(u32, broken[40 + 20 ..][0..4], side[1], .little);
        try equal(@as(?cursors.Image, null), try xcursor.parse(a, broken, 24));
    }
}

test "each shape goes by its name of CSS and of X11" {
    for (std.enums.values(Shape)) |shape| {
        const both = xcursor.names(shape);
        try expect(both[0].len > 0 and both[1].len > 0);
    }
    try equalStrings("bottom_right_corner", xcursor.names(.se_resize)[1]);
}

/// Files in memory, and the paths asked.
const Disk = struct {
    files: []const [2][]const u8,
    asked: std.ArrayList([]const u8) = .empty,
    arena: std.heap.ArenaAllocator,

    fn reader(self: *Disk) xcursor.Reader {
        return .{ .context = self, .readFn = read };
    }

    fn read(context: *anyopaque, a: std.mem.Allocator, path: []const u8) ?[]u8 {
        const self: *Disk = @ptrCast(@alignCast(context));
        const own = self.arena.allocator();
        self.asked.append(own, own.dupe(u8, path) catch unreachable) catch unreachable;
        for (self.files) |pair| {
            if (std.mem.eql(u8, pair[0], path)) return a.dupe(u8, pair[1]) catch unreachable;
        }
        return null;
    }

    fn was(self: *const Disk, path: []const u8) bool {
        for (self.asked.items) |known| if (std.mem.eql(u8, known, path)) return true;
        return false;
    }
};

test "the image is found in the themes named, in what they inherit, by either name, in the folders of the path" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const image = try file(a, &.{.{ .size = 48, .color = 7 }});
    const many = "Inherits=Mine, Base;Other A1 A2 A3 A4 A5 A6 A7 A8 A9 A10 A11 A12 A13 A14 A15 A16\nName=Default";
    var disk: Disk = .{ .arena = .init(gpa), .files = &.{
        .{ "/b/default/index.theme", many },
        .{ "/a/Mine/cursors/n-resize", "not a cursor" },
        .{ "/b/Other/cursors/top_side", image },
    } };
    defer disk.arena.deinit();
    var themes: xcursor.Themes = .init(gpa, .{ .path = "/a:/b", .theme = "Mine", .size = 48 }, disk.reader());
    defer themes.deinit();
    const found = (try themes.find(.n_resize, 24)).?;
    try equal(@as(u32, 7), found.pixels[0]);
    try expect(disk.was("/a/Base/cursors/top_side"));
    try expect(disk.was("/a/A12/index.theme"));
    try expect(!disk.was("/a/A13/index.theme"));
    try equal(@as(?cursors.Image, null), themes.source().loadFn(&themes, .w_resize, 24));
    try expect(disk.was("/b/A12/cursors/left_side"));
    try expect(!disk.was("/a/Yaru/index.theme"));
}

test "with no path, the themes are in the user's data, then the icons of the user and of the system" {
    var disk: Disk = .{ .arena = .init(gpa), .files = &.{} };
    defer disk.arena.deinit();
    const settings = [_]xcursor.Settings{ .{ .data_home = "/d", .home = "/h" }, .{ .home = "/h" }, .{} };
    const first = [_][]const u8{ "/d/icons/default/index.theme", "/h/.local/share/icons/default/index.theme", "/usr/share/icons/default/index.theme" };
    for (settings, first) |setting, path| {
        var themes: xcursor.Themes = .init(gpa, setting, disk.reader());
        defer themes.deinit();
        _ = try themes.find(.default, 24);
        try equalStrings(path, disk.asked.items[0]);
        disk.asked.clearRetainingCapacity();
    }
    var themes: xcursor.Themes = .init(gpa, .{ .home = "/h" }, disk.reader());
    defer themes.deinit();
    _ = try themes.find(.default, 24);
    try expect(disk.was("/h/.icons/Yaru/cursors/left_ptr"));
}

test "with no memory to look in, there is no image" {
    var disk: Disk = .{ .arena = .init(gpa), .files = &.{} };
    defer disk.arena.deinit();
    var failing: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var themes: xcursor.Themes = .init(failing.allocator(), .{}, disk.reader());
    defer themes.deinit();
    try equal(@as(?cursors.Image, null), themes.source().loadFn(&themes, .default, 24));
}
