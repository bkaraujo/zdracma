//! The functions of `StaticFiles`, the files a browser loads (the page, its scripts, styles and pictures) under a URL
//! prefix, as a filter of `protocol/http.zig`: from a list built into the binary or, in development, from a directory on
//! disk, so a change shows without a build. A filter rather than a route: the router matches one segment per parameter,
//! and the files may be nested. Counterpart of the Java `br.commons.web.filter.StaticFiles`.
//!
//! - `GET` or `HEAD` under `prefix` answers the file of that name, or 404. Any other method goes on.
//! - Any other `GET` or `HEAD` whose last segment has no dot (the address of a screen, `/` included) answers `shell`, the
//!   one page of the client, so a link straight to a screen opens it. Paths under `passthrough` (the API) go on.
//! - Every file carries an `ETag` and `Cache-Control: no-cache`: the browser asks again each time, and an
//!   `If-None-Match` with the same tag answers 304 with no body. The page also carries a `Content-Security-Policy` that
//!   lets it load only from the server itself.
//! - Built in: only the names of the list are served, so no path reaches anything else. From a directory: a name with
//!   `..`, a backslash, a NUL or a leading slash is refused, and the tag is a hash of the bytes read; a name the directory
//!   does not have is looked for in the list. A `name.css` it has only as `name.scss` or `name.sass` is compiled on each
//!   request (`lang/scss.zig`); an error of the sheet fails the request and is logged with its file and line.
const std = @import("std");
const Allocator = std.mem.Allocator;

const http = @import("protocol/http.zig");
const types = @import("web/filter/static_files/types.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web.filter.static_files";

/// `self` must outlive the server.
pub fn filter(self: *types.StaticFiles) http.Filter {
    return .{ .context = self, .call = run };
}

fn run(context: ?*anyopaque, arena: Allocator, request: *http.Request, next: http.Next) anyerror!http.Response {
    const answers = @import("web/filter/static_files/answer.zig");
    const self: *types.StaticFiles = @ptrCast(@alignCast(context));
    const name = self.nameOf(request.method, request.path) orelse return next.run(arena, request);
    const found = try self.find(arena, name) orelse return http.Response.init(.not_found, "");
    return answers.answer(arena, request, name, found);
}

/// The file `path` asks for; null when it is not for this filter.
pub fn nameOf(self: *const types.StaticFiles, method: http.Method, path: []const u8) ?[]const u8 {
    if (method != .get and method != .head) return null;
    for (self.passthrough) |kept| {
        if (std.mem.startsWith(u8, path, kept)) return null;
    }
    if (std.mem.startsWith(u8, path, self.prefix)) return path[self.prefix.len..];
    if (!screen(path)) return null;
    return self.shell;
}

/// The file named `name`; null when there is none. With a directory, a name it does not have is looked for in the
/// list: the files the binary writes itself are on no disk.
pub fn find(self: *const types.StaticFiles, arena: Allocator, name: []const u8) !?types.StaticFile {
    if (self.directory) |from| {
        if (try read(arena, from, name)) |found| return found;
    }
    for (self.files) |file| {
        if (std.mem.eql(u8, file.name, name)) return file;
    }
    return null;
}

/// The address of a screen: its last segment has no dot (`/`, `/extrato`, `/projetos/42`), unlike a file (`/favicon.ico`).
pub fn screen(path: []const u8) bool {
    const start = if (std.mem.findScalarLast(u8, path, '/')) |slash| slash + 1 else 0;
    return std.mem.findScalar(u8, path[start..], '.') == null;
}

/// A name that stays inside the directory.
pub fn safe(name: []const u8) bool {
    if (name.len == 0 or name[0] == '/') return false;
    if (std.mem.findAny(u8, name, "\\\x00") != null) return false;
    var parts = std.mem.splitScalar(u8, name, '/');
    while (parts.next()) |part| {
        if (std.mem.eql(u8, part, "..")) return false;
    }
    return true;
}

fn read(arena: Allocator, from: types.StaticDirectory, name: []const u8) !?types.StaticFile {
    var directory = from;

    const scss = @import("lang/scss.zig");
    var sheets: scss.Sheets = .{ .inner = .{ .context = &directory, .call = onDisk } };

    const logger = @import("logger.zig");
    const found = sheets.source().read(arena, name) catch |err| {
        const at = sheets.position;
        if (at.line > 0) logger.@"error"(module_name, "{s}:{d}: {t}", .{ at.file, at.line, err });
        return err;
    };
    const bytes = found orelse return null;
    return .{ .name = name, .bytes = bytes, .etag = try tag(arena, bytes) };
}

fn onDisk(context: *anyopaque, arena: Allocator, name: []const u8) anyerror!?[]const u8 {
    const from: *types.StaticDirectory = @ptrCast(@alignCast(context));
    if (!safe(name)) return null;
    return from.dir.readFileAlloc(from.io, name, arena, .limited(from.max_size)) catch |err| switch (err) {
        error.FileNotFound, error.IsDir, error.NotDir => null,
        else => err,
    };
}

/// The quoted tag of `bytes`, for the files read from the directory.
pub fn tag(arena: Allocator, bytes: []const u8) Allocator.Error![]const u8 {
    return std.fmt.allocPrint(arena, "\"{x:0>16}\"", .{std.hash.Wyhash.hash(0, bytes)});
}
