//! The cursor themes of the system (the Xcursor files GNOME and KDE draw from too), for a compositor that does not draw
//! the pointer's shapes itself. A theme is a folder of files, one per cursor name, each with images of a few sizes; the
//! folders are looked for where libXcursor looks (`XCURSOR_PATH`, or the icons of the user and of the system), the
//! theme being `XCURSOR_THEME`, the system's `default`, what they inherit, then the usual ones. The files are read by
//! the driver (`Reader`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const cursors = @import("infrastructure/ui/platform/linux/cursor.zig");
const Image = cursors.Image;
const Shape = cursors.Shape;

/// The first bytes of an Xcursor file.
const magic = "Xcur";
/// The type of an image in the file's table of contents; entries of other types are skipped.
const image_type: u32 = 0xfffd0002;
/// The bytes before the pixels of an image: header size, type, size, version, width, height, hot x, hot y, delay.
const chunk_header = 36;
/// What the format allows of a side.
const largest = 0x7fff;

/// The image of the file whose size is nearest `size`, its pixels in `a`; null when the file has none or is broken.
pub fn parse(a: Allocator, bytes: []const u8, size: u32) Allocator.Error!?Image {
    if (bytes.len < 16 or !std.mem.eql(u8, bytes[0..4], magic)) return null;
    const start = std.mem.readInt(u32, bytes[4..8], .little);
    const count = std.mem.readInt(u32, bytes[12..16], .little);
    const position = nearest(bytes, start, count, size) orelse return null;
    return image(a, bytes, position);
}

/// The little-endian word at `at`, null past the end.
fn word(bytes: []const u8, at: usize) ?u32 {
    if (at > bytes.len or bytes.len - at < 4) return null;
    return std.mem.readInt(u32, bytes[at..][0..4], .little);
}

/// Where the image nearest `size` starts, among the `count` entries of the table at `start`; the first of equals.
fn nearest(bytes: []const u8, start: u32, count: u32, size: u32) ?u32 {
    var best: ?u32 = null;
    var distance: u32 = std.math.maxInt(u32);
    for (0..count) |index| {
        const at = @as(usize, start) + index * 12;
        const kind = word(bytes, at) orelse return null;
        if (kind != image_type) continue;
        const nominal = word(bytes, at + 4) orelse return null;
        const away = @max(nominal, size) - @min(nominal, size);
        if (away >= distance) continue;
        distance = away;
        best = word(bytes, at + 8) orelse return null;
    }
    return best;
}

fn image(a: Allocator, bytes: []const u8, position: u32) Allocator.Error!?Image {
    var fields: [9]u32 = undefined;
    for (&fields, 0..) |*field, index| field.* = word(bytes, @as(usize, position) + index * 4) orelse return null;
    const width = fields[4];
    const height = fields[5];
    if (width == 0 or height == 0 or width > largest or height > largest) return null;
    const count = @as(usize, width) * height;
    // The header was read, so it is all there.
    const first = @as(usize, position) + chunk_header;
    if ((bytes.len - first) / 4 < count) return null;
    const pixels = try a.alloc(u32, count);
    for (pixels, 0..) |*pixel, index| pixel.* = std.mem.readInt(u32, bytes[first + index * 4 ..][0..4], .little);
    return .{ .width = width, .height = height, .hot = .{ @min(fields[6], width - 1), @min(fields[7], height - 1) }, .pixels = pixels };
}

/// The names a shape goes by: the one of CSS (newer themes) and the one of X11 (all of them).
pub fn names(shape: Shape) [2][]const u8 {
    return switch (shape) {
        .default => .{ "default", "left_ptr" },
        .n_resize => .{ "n-resize", "top_side" },
        .s_resize => .{ "s-resize", "bottom_side" },
        .w_resize => .{ "w-resize", "left_side" },
        .e_resize => .{ "e-resize", "right_side" },
        .nw_resize => .{ "nw-resize", "top_left_corner" },
        .ne_resize => .{ "ne-resize", "top_right_corner" },
        .sw_resize => .{ "sw-resize", "bottom_left_corner" },
        .se_resize => .{ "se-resize", "bottom_right_corner" },
    };
}

/// What the environment says: `XCURSOR_PATH`, `XCURSOR_THEME`, `XCURSOR_SIZE`, `XDG_DATA_HOME` and `HOME`.
pub const Settings = struct {
    path: ?[]const u8 = null,
    theme: ?[]const u8 = null,
    size: u32 = 24,
    data_home: ?[]const u8 = null,
    home: ?[]const u8 = null,
};

/// The whole file at `path` in `a`, null when it cannot be read.
pub const Reader = struct {
    context: *anyopaque,
    readFn: *const fn (context: *anyopaque, a: Allocator, path: []const u8) ?[]u8,
};

/// The themes most systems have, after the ones the system names.
const usual = [_][]const u8{ "Yaru", "Adwaita", "breeze_cursors", "DMZ-White" };
/// How many themes are looked in at most, inheritance included.
const most_themes = 16;

/// The pointer's images from the system's themes, as the `cursors.Source` of the session; `source` points to it.
pub const Themes = struct {
    gpa: Allocator,
    /// The images found, until the end.
    arena: std.heap.ArenaAllocator,
    settings: Settings,
    reader: Reader,

    pub fn init(gpa: Allocator, settings: Settings, reader: Reader) Themes {
        return .{ .gpa = gpa, .arena = .init(gpa), .settings = settings, .reader = reader };
    }

    pub fn deinit(self: *Themes) void {
        self.arena.deinit();
    }

    pub fn source(self: *Themes) cursors.Source {
        return .{ .context = self, .loadFn = load };
    }

    fn load(context: *anyopaque, shape: Shape, size: u32) ?Image {
        const self: *Themes = @ptrCast(@alignCast(context));
        return self.find(shape, size) catch null;
    }

    /// The image of `shape` of the first theme that has it, `size` being for the usual 24 pixels.
    pub fn find(self: *Themes, shape: Shape, size: u32) Allocator.Error!?Image {
        var scratch: std.heap.ArenaAllocator = .init(self.gpa);
        defer scratch.deinit();
        const a = scratch.allocator();
        const places = try self.folders(a);
        const looked = try self.themes(a, places);
        const wanted = @max(1, self.settings.size * size / 24);
        for (looked) |theme| {
            for (places) |folder| {
                const base = try std.fmt.allocPrint(a, "{s}/{s}/cursors", .{ folder, theme });
                if (try self.inFolder(a, base, shape, wanted)) |found| return found;
            }
        }
        return null;
    }

    /// The image of `shape` in the folder of a theme's cursors.
    fn inFolder(self: *Themes, a: Allocator, base: []const u8, shape: Shape, size: u32) Allocator.Error!?Image {
        for (names(shape)) |name| {
            const path = try std.fmt.allocPrint(a, "{s}/{s}", .{ base, name });
            const bytes = self.reader.readFn(self.reader.context, a, path) orelse continue;
            if (try parse(self.arena.allocator(), bytes, size)) |found| return found;
        }
        return null;
    }

    /// Where the themes are, in the order of libXcursor.
    fn folders(self: *const Themes, a: Allocator) Allocator.Error![]const []const u8 {
        var list: std.ArrayList([]const u8) = .empty;
        if (self.settings.path) |path| {
            var parts = std.mem.tokenizeScalar(u8, path, ':');
            while (parts.next()) |part| try list.append(a, part);
            return list.items;
        }
        const settings = self.settings;
        if (settings.data_home) |data| {
            try list.append(a, try std.fmt.allocPrint(a, "{s}/icons", .{data}));
        } else if (settings.home) |home| {
            try list.append(a, try std.fmt.allocPrint(a, "{s}/.local/share/icons", .{home}));
        }
        if (settings.home) |home| try list.append(a, try std.fmt.allocPrint(a, "{s}/.icons", .{home}));
        try list.appendSlice(a, &.{ "/usr/share/icons", "/usr/local/share/icons", "/usr/share/pixmaps" });
        return list.items;
    }

    /// The themes to look in: the one named, `default`, each followed by what it inherits, then the usual ones.
    fn themes(self: *Themes, a: Allocator, places: []const []const u8) Allocator.Error![]const []const u8 {
        var list: std.ArrayList([]const u8) = .empty;
        if (self.settings.theme) |theme| try add(a, &list, theme);
        try add(a, &list, "default");
        var index: usize = 0;
        while (index < list.items.len) : (index += 1) try self.inherited(a, &list, places, list.items[index]);
        for (usual) |theme| try add(a, &list, theme);
        return list.items;
    }

    /// The themes `theme` inherits, from the `Inherits=` of its `index.theme`.
    fn inherited(self: *Themes, a: Allocator, list: *std.ArrayList([]const u8), places: []const []const u8, theme: []const u8) Allocator.Error!void {
        for (places) |place| {
            const path = try std.fmt.allocPrint(a, "{s}/{s}/index.theme", .{ place, theme });
            const text = self.reader.readFn(self.reader.context, a, path) orelse continue;
            try parents(a, list, text);
        }
    }
};

/// The themes an `index.theme` inherits.
fn parents(a: Allocator, list: *std.ArrayList([]const u8), text: []const u8) Allocator.Error!void {
    const key = "Inherits=";
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, key)) continue;
        var themes_ = std.mem.tokenizeAny(u8, line[key.len..], ",; \t");
        while (themes_.next()) |parent| try add(a, list, parent);
    }
}

/// `theme` at the end of `list`, unless it is there or the list is full.
fn add(a: Allocator, list: *std.ArrayList([]const u8), theme: []const u8) Allocator.Error!void {
    if (list.items.len >= most_themes) return;
    for (list.items) |known| if (std.mem.eql(u8, known, theme)) return;
    try list.append(a, theme);
}
