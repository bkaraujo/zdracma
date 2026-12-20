//! The web client the server hands to the browser: the files of `module/dracma/src/web`, which `build.zig` builds into
//! the binary as `web_files`, under `/static/`, and `index.html` at the address of any screen. The API (`/api`) stays
//! out of it. In development, the directory of `dracma.server.web.directory` is read in their place, so a change shows
//! without a build.
const static_files = @import("commons/web/static_files.zig");

/// The files built into the binary, sorted by name.
pub const files: []const static_files.File = &@import("web_files").files;

/// What the server answers to the browser: the files built in or, with `directory`, the ones of that directory.
pub fn of(directory: ?static_files.Directory) static_files.StaticFiles {
    return .{ .files = files, .passthrough = &.{"/api"}, .directory = directory };
}
