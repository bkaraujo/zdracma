//! The files Exportar saves in the folder of downloads: a CSV as the web client writes it (UTF-8 with the mark that
//! spreadsheets read as such, fields divided by `;`).
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

/// Where the files go.
pub const Folder = struct { io: Io, path: []const u8 };

/// The folder of downloads, from the values of `XDG_DOWNLOAD_DIR` and `HOME`; null without either.
pub fn path(a: Allocator, download: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
    if (download) |found| {
        if (found.len > 0) return try a.dupe(u8, found);
    }
    const user = home orelse return null;
    if (user.len == 0) return null;
    return try std.fs.path.join(a, &.{ user, "Downloads" });
}

/// Where the folder of downloads is said: the values of `XDG_DOWNLOAD_DIR`, `XDG_CONFIG_HOME` and `HOME`.
pub const Places = struct { download: ?[]const u8 = null, config: ?[]const u8 = null, home: ?[]const u8 = null };

/// The folder of downloads in `io`: the one of the environment, else the one the desktop keeps in `user-dirs.dirs`,
/// else `Downloads`; none without one. `a` is an arena.
pub fn downloads(io: Io, a: Allocator, places: Places) ?Folder {
    const where = located(io, a, places) catch return null;
    return .{ .io = io, .path = where orelse return null };
}

fn located(io: Io, a: Allocator, places: Places) Allocator.Error!?[]const u8 {
    const home = places.home orelse return path(a, places.download, null);
    if (places.download != null) return path(a, places.download, home);
    const folder = places.config orelse try std.fs.path.join(a, &.{ home, ".config" });
    const file = try std.fs.path.join(a, &.{ folder, "user-dirs.dirs" });
    const text = Io.Dir.cwd().readFileAlloc(io, file, a, .limited(1 << 16)) catch "";
    return path(a, try configured(a, text, home), home);
}

/// `XDG_DOWNLOAD_DIR` of the text of `user-dirs.dirs`: quoted, absolute or under `$HOME/`; null without one.
pub fn configured(a: Allocator, text: []const u8, home: []const u8) Allocator.Error!?[]const u8 {
    var lines = std.mem.tokenizeAny(u8, text, "\r\n");
    while (lines.next()) |line| {
        const quoted = std.mem.cutPrefix(u8, line, "XDG_DOWNLOAD_DIR=\"") orelse continue;
        const value = std.mem.cutSuffix(u8, quoted, "\"") orelse continue;
        if (std.mem.cutPrefix(u8, value, "$HOME/")) |under| return try std.fs.path.join(a, &.{ home, under });
        if (std.fs.path.isAbsolute(value)) return try a.dupe(u8, value);
    }
    return null;
}

/// Writes `rows` as the file `name` of the folder, made when missing; with that name taken, `name (1)` and so on, so
/// that no file is written over. `scratch` is an arena.
pub fn save(scratch: Allocator, folder: Folder, name: []const u8, rows: []const []const []const u8) !void {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(scratch, "\u{FEFF}");
    for (rows, 0..) |row, at| {
        if (at > 0) try out.append(scratch, '\n');
        for (row, 0..) |value, column| {
            if (column > 0) try out.append(scratch, ';');
            try field(scratch, &out, value);
        }
    }
    const dir = try Io.Dir.cwd().createDirPathOpen(folder.io, folder.path, .{});
    defer dir.close(folder.io);
    const extension = std.fs.path.extension(name);
    const stem = name[0 .. name.len - extension.len];
    var free = name;
    var copy: usize = 1;
    while (true) : (copy += 1) {
        dir.writeFile(folder.io, .{ .sub_path = free, .data = out.items, .flags = .{ .exclusive = true } }) catch |err| {
            if (err != error.PathAlreadyExists) return err;
            free = try std.fmt.allocPrint(scratch, "{s} ({d}){s}", .{ stem, copy, extension });
            continue;
        };
        return;
    }
}

/// Quoted when it has what divides fields or lines. A spreadsheet runs a text that starts as a formula; an apostrophe
/// makes it a text again. An amount ("-1.234,56") is no formula.
fn field(scratch: Allocator, out: *std.ArrayList(u8), value: []const u8) Allocator.Error!void {
    const formula = value.len > 0 and std.mem.indexOfScalar(u8, "=+-@\t\r", value[0]) != null and !amount(value);
    const quoted = std.mem.indexOfAny(u8, value, "\";\r\n") != null;
    if (quoted) try out.append(scratch, '"');
    if (formula) try out.append(scratch, '\'');
    for (value) |byte| {
        if (byte == '"') try out.append(scratch, '"');
        try out.append(scratch, byte);
    }
    if (quoted) try out.append(scratch, '"');
}

/// "-1.234,56": a minus, digits and dots, a comma and two digits.
fn amount(value: []const u8) bool {
    if (value.len < 5 or value[0] != '-' or value[value.len - 3] != ',') return false;
    for (value[value.len - 2 ..]) |byte| if (!std.ascii.isDigit(byte)) return false;
    for (value[1 .. value.len - 3]) |byte| if (!std.ascii.isDigit(byte) and byte != '.') return false;
    return true;
}
