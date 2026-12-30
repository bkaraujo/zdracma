//! Writes the keysym tables of `platform/xkb/keysym.zig` from the headers of x11proto, run from the root as
//! `zig run build/keysyms/update.zig -- /usr/include/X11 module/dracma/src/main/infrastructure/ui/platform/xkb/keysyms`.
//! `names.txt` has a `<name> <keysym in hex>` line per `#define XK_<name>` of `keysymdef.h` and per
//! `#define <vendor>XK_<name>` of `XF86keysym.h`, `Sunkeysym.h`, `DECkeysym.h` and `HPkeysym.h` (named `<vendor><name>`,
//! as XKB writes them: `XF86AudioMute`, `SunProps`), sorted by name; the first of a name wins;
//! `unicode.txt`, a fixed line of 16 bytes `<keysym, 8 hex digits> <code point, 6 hex digits>` per keysym whose comment
//! gives its code point (`/* U+00E1 ... */`, or `/*(U+2022 ...)*/` when only alike), sorted by keysym, but for the
//! ones the rule of `keysym.zig` already makes (Latin-1, and `0x01000000` plus the code point); `LICENSE.txt` has the
//! notices of the headers.
const std = @import("std");

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    const io = init.io;
    const args = try init.minimal.args.toSlice(arena);
    if (args.len != 3) std.process.fatal("usage: {s} <X11 include directory> <output directory>", .{args[0]});

    const include = try std.Io.Dir.cwd().openDir(io, args[1], .{});
    defer include.close(io);
    const out = try std.Io.Dir.cwd().createDirPathOpen(io, args[2], .{});
    defer out.close(io);

    var keysyms: std.ArrayList(Keysym) = .empty;
    var license: std.ArrayList(u8) = .empty;
    for (headers) |header| {
        const text = try include.readFileAlloc(io, header.file, arena, .unlimited);
        for (header.vendors) |vendor| {
            const prefix = try std.fmt.allocPrint(arena, "#define {s}XK_", .{vendor});
            try collect(arena, text, prefix, vendor, &keysyms);
        }
        try license.print(arena, "{s}\n\n{s}\n\n", .{ header.file, notice(text) });
    }

    try out.writeFile(io, .{ .sub_path = "names.txt", .data = try names(arena, keysyms.items) });
    try out.writeFile(io, .{ .sub_path = "unicode.txt", .data = try unicode(arena, keysyms.items) });
    try out.writeFile(io, .{ .sub_path = "LICENSE.txt", .data = license.items });
}

/// The headers read, in order, and the prefixes of their names (`hp` for `hpXK_ClearLine`).
const headers = [_]struct { file: []const u8, vendors: []const []const u8 }{
    .{ .file = "keysymdef.h", .vendors = &.{""} },
    .{ .file = "XF86keysym.h", .vendors = &.{"XF86"} },
    .{ .file = "Sunkeysym.h", .vendors = &.{"Sun"} },
    .{ .file = "DECkeysym.h", .vendors = &.{"D"} },
    .{ .file = "HPkeysym.h", .vendors = &.{ "hp", "osf" } },
};

/// A `#define` of a header, its name with the vendor's prefix; `codepoint` is null when its comment gives none.
const Keysym = struct { name: []const u8, value: u32, codepoint: ?u21 };

/// The `#define <prefix><name> <value>` lines of `header`, each named `<named><name>`.
fn collect(arena: std.mem.Allocator, header: []const u8, prefix: []const u8, named: []const u8, into: *std.ArrayList(Keysym)) !void {
    var lines = std.mem.splitScalar(u8, header, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, prefix)) continue;
        var words = std.mem.tokenizeAny(u8, line[prefix.len..], " \t");
        const name = words.next() orelse continue;
        const value = parseValue(words.next() orelse continue) orelse continue;
        const full = try std.fmt.allocPrint(arena, "{s}{s}", .{ named, name });
        try into.append(arena, .{ .name = full, .value = value, .codepoint = codepoint(line) });
    }
}

/// `0x1008FF01`, or `_EVDEVK(0x231)` of `XF86keysym.h` (the kernel's code over `0x10081000`).
fn parseValue(text: []const u8) ?u32 {
    const evdev = "_EVDEVK(";
    if (std.mem.startsWith(u8, text, evdev)) {
        const end = std.mem.indexOfScalar(u8, text, ')') orelse return null;
        return 0x10081000 + (std.fmt.parseInt(u32, text[evdev.len..end], 0) catch return null);
    }
    return std.fmt.parseInt(u32, text, 0) catch null;
}

/// The code point of a `/* U+XXXX ... */` comment, or of a `/*(U+XXXX ...)*/` (alike), which libxkbcommon also types.
fn codepoint(line: []const u8) ?u21 {
    const at = std.mem.indexOf(u8, line, "/* U+") orelse std.mem.indexOf(u8, line, "/*(U+") orelse return null;
    const start = at + "/* U+".len;
    var end = start;
    while (end < line.len and std.ascii.isHex(line[end])) end += 1;
    return std.fmt.parseInt(u21, line[start..end], 16) catch null;
}

fn names(arena: std.mem.Allocator, keysyms: []Keysym) ![]const u8 {
    std.mem.sort(Keysym, keysyms, {}, struct {
        fn less(_: void, a: Keysym, b: Keysym) bool {
            return std.mem.order(u8, a.name, b.name) == .lt;
        }
    }.less);
    var text: std.ArrayList(u8) = .empty;
    var previous: []const u8 = "";
    for (keysyms) |keysym| {
        if (std.mem.eql(u8, keysym.name, previous)) continue;
        previous = keysym.name;
        try text.print(arena, "{s} {x}\n", .{ keysym.name, keysym.value });
    }
    return text.items;
}

fn unicode(arena: std.mem.Allocator, keysyms: []Keysym) ![]const u8 {
    std.mem.sort(Keysym, keysyms, {}, struct {
        fn less(_: void, a: Keysym, b: Keysym) bool {
            return a.value < b.value;
        }
    }.less);
    var text: std.ArrayList(u8) = .empty;
    var previous: ?u32 = null;
    for (keysyms) |keysym| {
        const point = keysym.codepoint orelse continue;
        if (implied(keysym.value) or previous == keysym.value) continue;
        previous = keysym.value;
        try text.print(arena, "{x:0>8} {x:0>6}\n", .{ keysym.value, point });
    }
    return text.items;
}

/// The keysyms whose code point `keysym.zig` reads from the keysym itself.
fn implied(value: u32) bool {
    return (value >= 0x20 and value <= 0x7e) or (value >= 0xa0 and value <= 0xff) or (value >= 0x01000100 and value <= 0x0110ffff);
}

/// The first comment of a header: its copyright and license.
fn notice(header: []const u8) []const u8 {
    const start = std.mem.indexOf(u8, header, "/*") orelse return "";
    const end = std.mem.indexOfPos(u8, header, start, "*/") orelse return "";
    return header[start .. end + 2];
}
