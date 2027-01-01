//! The functions of `screens/dialog/file_pick`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("infrastructure/ui/screens/dialog/file_pick/types.zig");
const Entry = types.Entry;
const FilePick = types.FilePick;
const Theme = @import("infrastructure/ui/toolkit.zig").theme.Theme;
const Ui = @import("infrastructure/ui/toolkit.zig").ui.Ui;

/// The most a folder shows.
const most = 2000;

pub fn init(gpa: Allocator) FilePick {
    return .{ .arena = .init(gpa) };
}

pub fn deinit(self: *FilePick) void {
    self.arena.deinit();
}

/// Opens on `folder`.
pub fn show(self: *FilePick, io: std.Io, folder: []const u8) !void {
    self.open = true;
    try enter(self, io, folder);
}

/// The path of the file taken on this frame, in `scratch`.
pub fn build(self: *FilePick, ui: *Ui, theme: *const Theme, io: std.Io, scratch: Allocator) !?[]const u8 {
    if (!self.open) return null;
    const dialogs = @import("infrastructure/ui/widgets.zig").dialog;

    const messages = @import("domain/shared.zig").messages;
    if (try dialogs.begin(ui, theme, .{ .name = "pick" }, messages.text("importing.ui.file.label"), 560)) self.open = false;
    const texts = @import("infrastructure/ui/widgets.zig").text;
    // What is painted is read at the end of the frame, and another folder empties the arena before it.
    const shown = try ui.scratch.dupe(u8, self.folder);
    try texts.label(ui, theme, .{ .name = "folder" }, shown, .{ .kind = .caption, .width = .{ .grow = 1 } });
    const taken = try list(self, ui, theme);
    if (self.unreadable or self.entries.len == 0) {
        const why = if (self.unreadable) messages.text("importing.ui.folder.unreadable") else messages.text("importing.ui.folder.empty");
        try texts.label(ui, theme, .{ .name = "none" }, why, .{ .kind = .muted, .width = .{ .grow = 1 } });
    }
    try dialogs.foot(ui);
    try dialogs.actions(ui, theme);
    const buttons = @import("infrastructure/ui/widgets.zig").button;
    if (try buttons.button(ui, theme, .{ .name = "up" }, messages.text("importing.ui.folder.up"), .{})) try up(self, io);
    if (try buttons.button(ui, theme, .{ .name = "cancel" }, messages.text("ui.common.cancel"), .{})) self.open = false;
    try ui.close();
    try dialogs.end(ui);

    const picked = taken orelse return null;
    const entry = self.entries[picked];
    const path = try std.fs.path.join(scratch, &.{ self.folder, entry.name });
    if (entry.folder) {
        try enter(self, io, path);
        return null;
    }
    self.open = false;
    return path;
}

/// The entry clicked.
fn list(self: *FilePick, ui: *Ui, theme: *const Theme) !?usize {
    const lists = @import("infrastructure/ui/widgets.zig").list;
    const rows: lists.Rows = .{ .count = self.entries.len, .height = ui.px(theme.row) };
    const range = try lists.begin(ui, theme, .{ .name = "entries" }, &self.scroll, rows, .{ .height = .{ .fixed = ui.px(280) } });
    var clicked: ?usize = null;
    const tables = @import("infrastructure/ui/widgets.zig").table;
    const columns = [_]tables.Column{.{ .title = "" }};
    for (self.entries[range.first..range.end], range.first..) |entry, index| {
        if ((try tables.row(ui, theme, index, false)).clicked) clicked = index;
        const name = try std.fmt.allocPrint(ui.scratch, "{s}{s}", .{ entry.name, if (entry.folder) "/" else "" });
        try tables.cell(ui, theme, &columns, 0, name);
        try tables.endRow(ui);
    }
    try lists.end(ui);
    return clicked;
}

fn up(self: *FilePick, io: std.Io) !void {
    const parent = std.fs.path.dirname(self.folder) orelse return;
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    // The path lives in the arena the new folder is read into.
    @memcpy(buffer[0..parent.len], parent);
    try enter(self, io, buffer[0..parent.len]);
}

/// Reads `folder`, which may live in the arena: it is copied before the arena is emptied.
fn enter(self: *FilePick, io: std.Io, folder: []const u8) !void {
    var buffer: [std.fs.max_path_bytes]u8 = undefined;
    if (folder.len > buffer.len) return;
    std.mem.copyForwards(u8, &buffer, folder);
    _ = self.arena.reset(.retain_capacity);
    const a = self.arena.allocator();
    self.folder = try a.dupe(u8, buffer[0..folder.len]);
    self.entries = &.{};
    self.scroll = .{};
    self.unreadable = false;
    self.entries = read(io, a, self.folder) catch |err| switch (err) {
        error.OutOfMemory => return err,
        else => blk: {
            self.unreadable = true;
            break :blk &.{};
        },
    };
}

/// The folders, then the PDF and CSV files, each by name; what is hidden is left out.
fn read(io: std.Io, a: Allocator, folder: []const u8) ![]const Entry {
    const dir = try std.Io.Dir.cwd().openDir(io, folder, .{ .iterate = true });
    defer dir.close(io);
    var found: std.ArrayList(Entry) = .empty;
    var all = dir.iterate();
    while (try all.next(io)) |entry| {
        if (found.items.len == most) break;
        const is_folder = entry.kind == .directory;
        if (entry.name[0] == '.' or (!is_folder and !accepted(entry.name))) continue;
        try found.append(a, .{ .name = try a.dupe(u8, entry.name), .folder = is_folder });
    }
    std.mem.sort(Entry, found.items, {}, before);
    return found.items;
}

fn accepted(name: []const u8) bool {
    const extension = std.fs.path.extension(name);
    return std.ascii.eqlIgnoreCase(extension, ".pdf") or std.ascii.eqlIgnoreCase(extension, ".csv");
}

fn before(_: void, a: Entry, b: Entry) bool {
    if (a.folder != b.folder) return a.folder;
    return std.ascii.lessThanIgnoreCase(a.name, b.name);
}
