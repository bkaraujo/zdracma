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

/// The folder of downloads in `io`; none without one. `a` is an arena.
pub fn downloads(io: Io, a: Allocator, download: ?[]const u8, home: ?[]const u8) ?Folder {
    const where = path(a, download, home) catch return null;
    return .{ .io = io, .path = where orelse return null };
}

/// Writes `rows` as the file `name` of the folder, made when missing. `scratch` is an arena.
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
    var dir = try Io.Dir.cwd().createDirPathOpen(folder.io, folder.path, .{});
    defer dir.close(folder.io);
    try dir.writeFile(folder.io, .{ .sub_path = name, .data = out.items });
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
