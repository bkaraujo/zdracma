//! The session with a made-up compositor and system, as most tests of the window and of the input start it.
const std = @import("std");
const gpa = std.testing.allocator;

const compositor = @import("compositor.zig");
const id = compositor.id;
const input = @import("input.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");

pub const Fixture = struct {
    memory: compositor.Memory,
    files: input.Files,
    layout: input.Layout,
    session: sessions.Session,
    server: compositor.Server,
    arena: std.heap.ArenaAllocator,

    pub fn init(self: *Fixture) !void {
        self.memory = .{ .gpa = gpa };
        self.files = .{};
        self.layout = .{};
        const system = input.system(&self.files, &self.layout);
        self.session = try .init(gpa, self.memory.source(), system, .{ .title = "dracma", .app_id = "app" });
        self.server = .init(gpa);
        self.arena = .init(gpa);
    }

    pub fn deinit(self: *Fixture) void {
        self.arena.deinit();
        self.server.deinit();
        self.session.deinit();
        self.files.deinit();
    }

    pub fn requests(self: *Fixture) ![]const compositor.Sent {
        return self.server.requests(&self.session, self.arena.allocator());
    }

    pub fn expectPairs(self: *Fixture, expected: []const [2]u32) !void {
        const got = try compositor.pairs(self.arena.allocator(), try self.requests());
        try std.testing.expectEqualSlices([2]u32, expected, got);
    }

    /// The client asks for the registry, the compositor announces its globals, and the window is made.
    pub fn boot(self: *Fixture) !void {
        try self.session.start();
        try self.server.announceAll(&self.session);
        try self.server.say(&self.session, id.callback, 0, .{@as(u32, 0)});
        _ = try self.requests();
    }

    /// The compositor says how big the window is and in which state; `states` are `xdg_toplevel` states.
    pub fn configure(self: *Fixture, width: i32, height: i32, states: []const u32) !void {
        const wire = @import("infrastructure/ui/platform/linux/wire.zig");
        const array: wire.Array = .{ .bytes = std.mem.sliceAsBytes(states) };
        try self.server.say(&self.session, id.toplevel, 0, .{ width, height, array });
        try self.server.say(&self.session, id.xdg_surface, 0, .{@as(u32, 77)});
    }
};

pub fn fixed(pixels: i32) i32 {
    return pixels * 256;
}

/// A window of 400 × 300, active, with a pointer and a keyboard (the last objects made).
pub fn withPointer(f: *Fixture) !void {
    try f.boot();
    try f.configure(400, 300, &.{4});
    try f.server.say(&f.session, id.seat, 0, .{@as(u32, 3)});
    try f.expectPairs(&.{ .{ id.xdg_surface, 4 }, .{ id.seat, 0 }, .{ id.seat, 1 } });
    while (f.session.pop()) |_| {}
}

pub fn motion(f: *Fixture, x: i32, y: i32) !void {
    try f.server.say(&f.session, id.pointer, 2, .{ @as(u32, 1), fixed(x), fixed(y) });
}

pub fn click(f: *Fixture, button: u32, state: u32) !void {
    try clickAt(f, button, state, 2);
}

/// A click at `time`, the compositor's milliseconds.
pub fn clickAt(f: *Fixture, button: u32, state: u32, time: u32) !void {
    try f.server.say(&f.session, id.pointer, 3, .{ @as(u32, 50), time, button, state });
}
