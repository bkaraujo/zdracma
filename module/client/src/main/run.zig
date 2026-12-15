//! The client mode of `dracma`: the entry point of the platform being compiled.
const std = @import("std");
const builtin = @import("builtin");
const applications = @import("app/app.zig");
const homes = @import("app/home.zig");
const books = @import("app/book.zig");
const actions = @import("app/actions.zig");
const messages = @import("domain/messages.zig");

const platform = switch (builtin.os.tag) {
    .linux => if (builtin.abi.isAndroid()) @import("platform/android/main.zig") else @import("platform/linux/main.zig"),
    .windows => @import("platform/windows/main.zig"),
    else => @compileError("unsupported platform"),
};

/// The app lives as long as the platform's loop.
// coverage: off
pub fn run(init: std.process.Init) void {
    var application: applications.Application = .init(init.gpa);
    defer application.deinit();
    application.start(actions.today(init.io));
    application.book = open(init) catch null;
    application.catalog = messages.load(init.arena.allocator(), init.io, init.environ_map.get("DRACMA_CONFIG")) catch null;
    platform.main(init, application.app());
}

/// The book of this device, in its folder of data (made the first time).
// coverage: off
fn open(init: std.process.Init) !?books.Book {
    const arena = init.arena.allocator();
    const where = try homes.path(arena, init.environ_map.get("XDG_DATA_HOME"), init.environ_map.get("HOME")) orelse return null;
    const dir = try std.Io.Dir.cwd().createDirPathOpen(init.io, where, .{});
    const home = try homes.load(init.io, dir, arena);
    return try books.Book.open(init.gpa, init.io, dir, arena, home.ledger, home.device);
}

// Compiles the catalog: a message missing in one language fails the build.
comptime {
    _ = messages.load;
}
