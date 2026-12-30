//! The types of `web/filter/static_files`. The functions are in the other files of the directory; a type names the ones
//! that are its methods.
const std = @import("std");

const files_functions = @import("web/filter/static_files/static_files.zig");

/// One file of the list built into the binary.
pub const StaticFile = struct {
    /// The path under the prefix, with `/` between folders and no leading slash: `scripts/app.js`.
    name: []const u8,
    bytes: []const u8,
    /// Quoted, as it goes in the header: `"3f2a…"`.
    etag: []const u8,
};

/// Where the bytes come from in development; null, the list.
pub const StaticDirectory = struct {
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
    files: []const StaticFile = &.{},
    /// The name of the page answered for the address of a screen; null, none.
    shell: ?[]const u8 = "index.html",
    /// Prefixes that go on to the next link, never answered here: the API.
    passthrough: []const []const u8 = &.{},
    directory: ?StaticDirectory = null,

    pub const filter = files_functions.filter;
    pub const nameOf = files_functions.nameOf;
    pub const find = files_functions.find;
};
