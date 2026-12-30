//! What the desktop finds the app by: its `.desktop` file, named after the `app_id` of the window, and its icon. On
//! Wayland the taskbar takes the icon from there and not from the window. Both are kept in the user's data directory
//! (`$XDG_DATA_HOME`, else `~/.local/share`) and written again only when they are not what they should be.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

/// The name of the app for the desktop: the `app_id` of the window, and the name of its icon and of its entry.
pub const app_id = "br.comunidade.dracma";
/// Where the icon and the entry go, from the data directory.
pub const icon_dir = "icons/hicolor/256x256/apps";
pub const icon_file = icon_dir ++ "/" ++ app_id ++ ".png";
pub const entry_dir = "applications";
pub const entry_file = entry_dir ++ "/" ++ app_id ++ ".desktop";

/// 256 by 256, made from `docs/logo.jpeg`.
pub const icon = @embedFile("icon.png");

/// How the app is opened again.
pub const Program = struct {
    /// The absolute path of the executable.
    path: []const u8,
    /// The mode it was opened in; empty for the one of its `application.yaml`.
    mode: []const u8 = "",
};

/// The file to open again: `appimage` when the executable runs from inside it (`appdir`, where it is mounted, gone when
/// it closes), else the executable. Both are inherited, so another AppImage's may be there.
pub fn programPath(executable: []const u8, appimage: ?[]const u8, appdir: ?[]const u8) []const u8 {
    const file = appimage orelse return executable;
    const mounted = appdir orelse return executable;
    if (mounted.len == 0 or !std.mem.startsWith(u8, executable, mounted)) return executable;
    return file;
}

/// The data directory, from the values of `XDG_DATA_HOME` (ignored when relative, as its specification says) and `HOME`;
/// null without either.
pub fn dataHome(a: Allocator, data_home: ?[]const u8, home: ?[]const u8) Allocator.Error!?[]const u8 {
    if (data_home) |data| if (std.fs.path.isAbsolute(data)) return data;
    const user = home orelse return null;
    if (!std.fs.path.isAbsolute(user)) return null;
    return try std.fs.path.join(a, &.{ user, ".local", "share" });
}

/// Leaves the icon and the entry in `dir`, whose absolute path is `where`; true when one of them was written.
pub fn install(io: Io, arena: Allocator, dir: Io.Dir, where: []const u8, program: Program) !bool {
    // The icon by its path: a name would depend on the cache of the icon theme, which may be old.
    const text = try entry(arena, program, try std.fs.path.join(arena, &.{ where, icon_file }));
    try dir.createDirPath(io, icon_dir);
    try dir.createDirPath(io, entry_dir);
    // The icon first: the desktop reads it as soon as it sees the entry.
    const drawn = try keep(io, arena, dir, icon_file, icon);
    const listed = try keep(io, arena, dir, entry_file, text);
    return drawn or listed;
}

/// `data` in the file `name`; false when it was there already.
fn keep(io: Io, arena: Allocator, dir: Io.Dir, name: []const u8, data: []const u8) !bool {
    const found = dir.readFileAlloc(io, name, arena, .limited(1 << 20)) catch "";
    if (std.mem.eql(u8, found, data)) return false;
    try dir.writeFile(io, .{ .sub_path = name, .data = data });
    return true;
}

/// The text of the `.desktop` file. `TryExec` hides it once the executable is gone; `Path` keeps the log beside it.
pub fn entry(arena: Allocator, program: Program, icon_path: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "[Desktop Entry]\nType=Application\nName=Dracma\nComment=Finanças pessoais\n");
    try out.appendSlice(arena, "Categories=Office;Finance;\nTerminal=false\nStartupWMClass=" ++ app_id ++ "\nIcon=");
    try value(arena, &out, icon_path);
    try out.appendSlice(arena, "\nTryExec=");
    try value(arena, &out, program.path);
    try out.appendSlice(arena, "\nPath=");
    try value(arena, &out, std.fs.path.dirname(program.path) orelse "/");
    try out.appendSlice(arena, "\nExec=");
    try quoted(arena, &out, program.path);
    if (program.mode.len > 0) {
        try out.append(arena, ' ');
        try quoted(arena, &out, program.mode);
    }
    try out.append(arena, '\n');
    return out.items;
}

/// A string of the file: the backslash is its escape, and a line cannot be broken.
fn value(arena: Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |byte| {
        if (std.ascii.isControl(byte)) return error.InvalidPath;
        if (byte == '\\') try out.append(arena, '\\');
        try out.append(arena, byte);
    }
}

/// An argument of `Exec`: between quotes, escaped for them and then again as a string; `%` starts a field code.
fn quoted(arena: Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    try out.append(arena, '"');
    for (text) |byte| {
        if (std.ascii.isControl(byte)) return error.InvalidPath;
        try out.appendSlice(arena, switch (byte) {
            '"', '`', '$' => "\\\\",
            '\\' => "\\\\\\",
            '%' => "%",
            else => "",
        });
        try out.append(arena, byte);
    }
    try out.append(arena, '"');
}
