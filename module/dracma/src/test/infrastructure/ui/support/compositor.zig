//! A compositor made up for the tests of the window: it says what a real one says (the globals, the configures, the
//! pointer), and lists what the client asked, as `(object, opcode)` and the body.
const std = @import("std");
const Allocator = std.mem.Allocator;

const buffers = @import("infrastructure/ui/platform/linux/buffers.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// The ids of the objects the client makes, in the order it makes them with every global announced.
pub const id = struct {
    pub const registry = 2;
    pub const callback = 3;
    pub const compositor = 4;
    pub const shm = 5;
    pub const wm_base = 6;
    pub const seat = 7;
    pub const decoration_manager = 8;
    pub const viewporter = 9;
    pub const scale_manager = 10;
    pub const data_device_manager = 11;
    pub const output = 12;
    pub const data_device = 13;
    pub const surface = 14;
    pub const xdg_surface = 15;
    pub const toplevel = 16;
    pub const decoration = 17;
    pub const viewport = 18;
    pub const scale = 19;
    pub const pointer = 20;
    pub const keyboard = 21;
};

/// Memory for the buffers from the heap, with fake descriptors; it can be told to fail.
pub const Memory = struct {
    gpa: Allocator,
    fail: bool = false,
    created: u32 = 0,
    destroyed: u32 = 0,

    pub fn source(self: *Memory) buffers.ShmSource {
        return .{ .context = self, .createFn = create, .destroyFn = destroy };
    }

    fn create(context: *anyopaque, bytes: usize) error{ShmFailed}!buffers.Mapping {
        const self: *Memory = @ptrCast(@alignCast(context));
        if (self.fail) return error.ShmFailed;
        const pixels = self.gpa.alloc(u32, bytes / 4) catch return error.ShmFailed;
        @memset(pixels, 0);
        self.created += 1;
        return .{ .fd = 100 + @as(i32, @intCast(self.created)), .pixels = pixels };
    }

    fn destroy(context: *anyopaque, pixels: []u32) void {
        const self: *Memory = @ptrCast(@alignCast(context));
        self.destroyed += 1;
        self.gpa.free(pixels);
    }
};

pub const Sent = struct { object: u32, opcode: u16, body: []const u8 };

pub const Server = struct {
    gpa: Allocator,
    out: wire.Outbox,
    log: wire.Inbox,

    pub fn init(gpa: Allocator) Server {
        return .{ .gpa = gpa, .out = .{ .gpa = gpa }, .log = .{ .gpa = gpa } };
    }

    pub fn deinit(self: *Server) void {
        self.out.deinit();
        self.log.deinit();
    }

    /// An event of `object`, delivered to `session` with its descriptors.
    pub fn say(self: *Server, session: *sessions.Session, object: u32, opcode: u16, args: anytype) !void {
        try self.out.send(object, opcode, args);
        defer self.out.clear();
        try session.feed(self.out.bytes.items, self.out.fds.items);
    }

    /// The registry announces a global.
    pub fn announce(self: *Server, session: *sessions.Session, name: u32, interface: []const u8) !void {
        try self.say(session, id.registry, 0, .{ name, interface, @as(u32, 9) });
    }

    pub fn announceAll(self: *Server, session: *sessions.Session) !void {
        const names = [_][]const u8{
            "wl_compositor",
            "wl_shm",
            "xdg_wm_base",
            "wl_seat",
            "zxdg_decoration_manager_v1",
            "wp_viewporter",
            "wp_fractional_scale_manager_v1",
            "wl_data_device_manager",
            "wl_output",
        };
        for (names, 1..) |name, number| try self.announce(session, @intCast(number), name);
    }

    /// Everything the client asked since the last call, bodies in `arena`; the requests are taken out of the session.
    pub fn requests(self: *Server, session: *sessions.Session, arena: Allocator) ![]const Sent {
        try self.log.feed(session.out.bytes.items);
        session.out.clear();
        var list: std.ArrayList(Sent) = .empty;
        while (try self.log.next()) |message| {
            try list.append(arena, .{ .object = message.object, .opcode = message.opcode, .body = try arena.dupe(u8, message.body) });
        }
        return list.items;
    }
};

/// `(object, opcode)` of each request, to compare with a list.
pub fn pairs(arena: Allocator, sent: []const Sent) ![]const [2]u32 {
    const list = try arena.alloc([2]u32, sent.len);
    for (sent, list) |request, *pair| pair.* = .{ request.object, request.opcode };
    return list;
}
