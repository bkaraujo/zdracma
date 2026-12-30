//! The files a browser loads (the page, its scripts, styles and pictures) under a URL prefix, as a filter of
//! `protocol/http/server.zig`: from a list built into the binary or, in development, from a directory on disk, so a
//! change shows without a build. A filter rather than a route: the router matches one segment per parameter, and the
//! files may be nested. Counterpart of the Java `br.commons.web.filter.StaticFiles`.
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

const message = @import("protocol/http/message.zig");
const Method = @import("protocol/http/method.zig").Method;
const server = @import("protocol/http/server.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.web";

/// One file of the list built into the binary.
pub const File = struct {
    /// The path under the prefix, with `/` between folders and no leading slash: `scripts/app.js`.
    name: []const u8,
    bytes: []const u8,
    /// Quoted, as it goes in the header: `"3f2a…"`.
    etag: []const u8,
};

/// Where the bytes come from in development; null, the list.
pub const Directory = struct {
    dir: std.Io.Dir,
    io: std.Io,
    /// The largest file read; a larger one fails the request.
    max_size: usize = 16 << 20,
};

/// What a page may load and where it may send: only the server itself, nothing inline, no frames around it.
pub const content_security_policy = "default-src 'self'; img-src 'self' data:; object-src 'none'; base-uri 'none'; " ++
    "frame-ancestors 'none'; form-action 'self'";

/// What is served and where; the slices are the caller's and must outlive the server.
pub const StaticFiles = struct {
    /// The URL prefix of the files, slashes included.
    prefix: []const u8 = "/static/",
    files: []const File = &.{},
    /// The name of the page answered for the address of a screen; null, none.
    shell: ?[]const u8 = "index.html",
    /// Prefixes that go on to the next link, never answered here: the API.
    passthrough: []const []const u8 = &.{},
    directory: ?Directory = null,

    /// `self` must outlive the server.
    pub fn filter(self: *StaticFiles) server.Filter {
        return .{ .context = self, .call = run };
    }

    fn run(context: ?*anyopaque, arena: Allocator, request: *message.Request, next: server.Next) anyerror!message.Response {
        const self: *StaticFiles = @ptrCast(@alignCast(context));
        const name = self.nameOf(request.method, request.path) orelse return next.run(arena, request);
        const found = try self.find(arena, name) orelse return message.Response.init(.not_found, "");
        return answer(arena, request, name, found);
    }

    /// The file `path` asks for; null when it is not for this filter.
    pub fn nameOf(self: *const StaticFiles, method: Method, path: []const u8) ?[]const u8 {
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
    pub fn find(self: *const StaticFiles, arena: Allocator, name: []const u8) !?File {
        if (self.directory) |from| {
            if (try read(arena, from, name)) |found| return found;
        }
        for (self.files) |file| {
            if (std.mem.eql(u8, file.name, name)) return file;
        }
        return null;
    }
};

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

fn read(arena: Allocator, from: Directory, name: []const u8) !?File {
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
    const from: *Directory = @ptrCast(@alignCast(context));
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

fn answer(arena: Allocator, request: *const message.Request, name: []const u8, file: File) !message.Response {
    const unchanged = matches(request.header("if-none-match"), file.etag);
    var out = message.Response.init(if (unchanged) .not_modified else .ok, if (unchanged) "" else file.bytes);
    try out.header(arena, "etag", file.etag);
    try out.header(arena, "cache-control", "no-cache");
    if (unchanged) return out;
    try out.header(arena, "content-type", contentType(name));
    try out.header(arena, "x-content-type-options", "nosniff");
    if (std.mem.endsWith(u8, name, ".html")) try out.header(arena, "content-security-policy", content_security_policy);
    return out;
}

/// Whether the tags of `If-None-Match` (a list, or `*`) hold `etag`.
pub fn matches(header: ?[]const u8, etag: []const u8) bool {
    const value = header orelse return false;
    var tags = std.mem.splitScalar(u8, value, ',');
    while (tags.next()) |raw| {
        const each = std.mem.trim(u8, raw, " \t");
        const bare = if (std.mem.startsWith(u8, each, "W/")) each[2..] else each;
        if (std.mem.eql(u8, bare, "*") or std.mem.eql(u8, bare, etag)) return true;
    }
    return false;
}

/// The `Content-Type` of each extension served.
const types = [_]struct { []const u8, []const u8 }{
    .{ ".html", "text/html; charset=UTF-8" },
    .{ ".css", "text/css; charset=UTF-8" },
    .{ ".js", "text/javascript; charset=UTF-8" },
    .{ ".json", "application/json; charset=UTF-8" },
    .{ ".webmanifest", "application/manifest+json" },
    .{ ".txt", "text/plain; charset=UTF-8" },
    .{ ".svg", "image/svg+xml" },
    .{ ".png", "image/png" },
    .{ ".ico", "image/x-icon" },
    .{ ".ttf", "font/ttf" },
    .{ ".woff2", "font/woff2" },
};

/// The `Content-Type` of `name`, by its extension; bytes with no known type are `application/octet-stream`.
pub fn contentType(name: []const u8) []const u8 {
    for (types) |entry| {
        if (std.mem.endsWith(u8, name, entry[0])) return entry[1];
    }
    return "application/octet-stream";
}
