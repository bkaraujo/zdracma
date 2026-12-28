//! The web client the server hands to the browser: the files of `module/dracma/src/web`, which `build.zig` builds into
//! the binary as `web_files`, under `/static/`, and `index.html` at the address of any screen. The API (`/api`) stays
//! out of it. Two more files are written at compile time: `wire.js`, the messages of the API from the structs of
//! `http/wire`, and `messages.js`, the messages of the business. In development, the directory of
//! `dracma.server.web.directory` is read in their place, so a change shows without a build; the two written here still
//! come from the binary.
const std = @import("std");

const static_files = @import("commons/web/static_files.zig");
const web_schema = @import("infrastructure/http/wire/web_schema.zig");

const wire_js = web_schema.script("Wire", .{
    .access = @import("infrastructure/http/wire/access_wire.zig"),
    .ledger = @import("infrastructure/http/wire/ledger_wire.zig"),
    .screen = @import("infrastructure/http/wire/screen_wire.zig"),
    .report = @import("infrastructure/http/wire/report_wire.zig"),
    .import = @import("infrastructure/http/wire/import_wire.zig"),
    .admin = @import("infrastructure/http/wire/admin_wire.zig"),
});
const messages_js = web_schema.properties("Messages", @import("domain/shared/messages.zig").portuguese);

/// The files written at compile time.
pub const generated = [_]static_files.File{
    .{ .name = "messages.js", .bytes = messages_js, .etag = web_schema.etag(messages_js) },
    .{ .name = "wire.js", .bytes = wire_js, .etag = web_schema.etag(wire_js) },
};

/// The address of the web client for a browser on this machine, written in `out`: a server that listens on every
/// interface is reached by `localhost`, and an IPv6 address goes in brackets.
pub fn url(out: []u8, address: []const u8, port: u16) std.fmt.BufPrintError![]const u8 {
    const every = std.mem.eql(u8, address, "0.0.0.0") or std.mem.eql(u8, address, "::");
    if (every) return std.fmt.bufPrint(out, "http://localhost:{d}", .{port});
    if (std.mem.findScalar(u8, address, ':') != null) return std.fmt.bufPrint(out, "http://[{s}]:{d}", .{ address, port });
    return std.fmt.bufPrint(out, "http://{s}:{d}", .{ address, port });
}

/// The files built into the binary, those of the directory and the ones written here, sorted by name.
pub const files: []const static_files.File = &sorted(@import("web_files").files ++ generated);

fn sorted(comptime given: anytype) @TypeOf(given) {
    comptime {
        var out = given;
        for (1..out.len) |start| {
            var at = start;
            while (at > 0 and std.mem.order(u8, out[at - 1].name, out[at].name) == .gt) : (at -= 1) {
                const kept = out[at];
                out[at] = out[at - 1];
                out[at - 1] = kept;
            }
        }
        return out;
    }
}

/// What the server answers to the browser: the files built in or, with `directory`, the ones of that directory (and the
/// ones written here, which are not on disk).
pub fn of(directory: ?static_files.Directory) static_files.StaticFiles {
    return .{ .files = files, .passthrough = &.{"/api"}, .directory = directory };
}
