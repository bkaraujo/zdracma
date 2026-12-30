//! The memory the window is drawn in and how it reaches the X server. With MIT-SHM 1.2 the memory (a file in memory)
//! is handed to the server once (`ShmAttachFd`) and each frame only says which rectangles to copy from it
//! (`ShmPutImage`); the memory is busy until the server says it copied it (`ShmCompletion`). Without it, or when it
//! fails (another machine's server, a container without shared memory), the pixels go in the requests (`PutImage`),
//! in strips that fit the longest request. One buffer: what the server shows is always also here, so an `Expose` is
//! sent again from it without drawing.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const surfaces = @import("infrastructure/ui/gfx/cpu/surface.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;

/// MIT-SHM as the server has it: its major opcode and first event (0 when it has none), and whether it is used.
pub const Shm = struct { major: u8 = 0, event: u8 = 0, usable: bool = false };

/// The one buffer of the window and where it is with the server; `width` and `height` in pixels.
pub const Image = struct {
    pixels: []u32 = &.{},
    width: u32 = 0,
    height: u32 = 0,
    /// A frame was drawn in it.
    drawn: bool = false,
    /// The segment of MIT-SHM the server has of this memory, 0 for none.
    segment: u32 = 0,
    /// `ShmPutImage` not yet copied by the server.
    in_flight: u32 = 0,
    /// A frame was asked for while the memory was busy.
    starved: bool = false,
    shm: Shm = .{},
};

/// A buffer to draw in. `fresh`: nothing shown before is in it, so all of it must be drawn.
pub const Target = struct { surface: surfaces.Surface, fresh: bool };

/// The memory, the size of the window (made again when the size changed); null while the server is still copying it,
/// and then a `redraw` comes when it is done.
pub fn acquire(session: *Session) Error!?Target {
    const image = &session.image;
    const size = session.size();
    if (size[0] != image.width or size[1] != image.height) try resize(session, size[0], size[1]);
    if (image.in_flight > 0) {
        image.starved = true;
        return null;
    }
    const surface: surfaces.Surface = .{ .pixels = image.pixels, .width = image.width, .height = image.height, .stride = image.width };
    return .{ .surface = surface, .fresh = !image.drawn };
}

fn resize(session: *Session, width: u32, height: u32) Error!void {
    try release(session);
    const memory = session.system.memory;
    const mapping = try memory.createFn(memory.context, @as(usize, width) * height * 4);
    const image = &session.image;
    const shm = image.shm;
    image.* = .{ .pixels = mapping.pixels, .width = width, .height = height, .shm = shm };
    if (!image.shm.usable) return session.system.files.close(mapping.fd);
    errdefer session.system.files.close(mapping.fd);
    const segment = try session.ids.make();
    _ = try session.out.begin(image.shm.major, protocol.shm_attach_fd);
    try session.out.card32(segment);
    try session.out.bytes.appendSlice(session.gpa, &.{ 1, 0, 0, 0 });
    try session.out.end(session.setup.max_request);
    try session.out.fd(mapping.fd);
    image.segment = segment;
}

/// The memory goes, and the server is told to let go of its segment.
fn release(session: *Session) Error!void {
    forget(session);
    const image = &session.image;
    if (image.segment == 0) return;
    _ = try session.out.begin(image.shm.major, protocol.shm_detach);
    try session.out.card32(image.segment);
    try session.out.end(session.setup.max_request);
    image.segment = 0;
}

/// The memory goes; the server lets go of the segment when the connection closes.
pub fn deinit(session: *Session) void {
    forget(session);
}

fn forget(session: *Session) void {
    const image = &session.image;
    if (image.pixels.len != 0) session.system.memory.destroyFn(session.system.memory.context, image.pixels);
    image.pixels = &.{};
    image.width = 0;
    image.height = 0;
}

/// `rects` of the memory (drawn in it) are copied to the window.
pub fn put(session: *Session, rects: []const commands.Rect) Error!void {
    session.image.drawn = true;
    for (rects) |rect| {
        const inside = clamp(rect, session.image.width, session.image.height) orelse continue;
        if (session.image.segment != 0) try putShared(session, inside) else try putPlain(session, inside);
    }
}

/// The part of `rect` inside the memory; null when none.
fn clamp(rect: commands.Rect, width: u32, height: u32) ?commands.Rect {
    const x0 = @max(rect.x, 0);
    const y0 = @max(rect.y, 0);
    const x1 = @min(rect.x + rect.w, @as(i32, @intCast(width)));
    const y1 = @min(rect.y + rect.h, @as(i32, @intCast(height)));
    if (x1 <= x0 or y1 <= y0) return null;
    return .{ .x = x0, .y = y0, .w = x1 - x0, .h = y1 - y0 };
}

fn putShared(session: *Session, rect: commands.Rect) Error!void {
    const image = &session.image;
    const out = &session.out;
    _ = try out.begin(image.shm.major, protocol.shm_put_image);
    try out.card32(session.window);
    try out.card32(session.gc);
    for ([_]u32{ image.width, image.height }) |side| try out.card16(@intCast(side));
    for ([_]i32{ rect.x, rect.y, rect.w, rect.h, rect.x, rect.y }) |value| try out.card16(@intCast(value));
    try out.bytes.appendSlice(out.gpa, &.{ session.setup.depth, protocol.format_z_pixmap, 1, 0 });
    try out.card32(image.segment);
    try out.card32(0);
    try out.end(session.setup.max_request);
    image.in_flight += 1;
}

/// The bytes of a `PutImage` before its pixels.
const put_header = 24;

/// In strips as long as a request may be: whole rows, or parts of a row when one does not fit.
fn putPlain(session: *Session, rect: commands.Rect) Error!void {
    const room = session.setup.max_request * 4 - put_header;
    const columns: u32 = @min(room / 4, @as(u32, @intCast(rect.w)));
    const rows: i32 = @intCast(room / (columns * 4));
    const wide: i32 = @intCast(columns);
    var y = rect.y;
    while (y < rect.y + rect.h) : (y += rows) {
        var x = rect.x;
        while (x < rect.x + rect.w) : (x += wide) {
            try putRows(session, .{ .x = x, .y = y, .w = @min(wide, rect.x + rect.w - x), .h = @min(rows, rect.y + rect.h - y) });
        }
    }
}

fn putRows(session: *Session, rect: commands.Rect) Error!void {
    const out = &session.out;
    _ = try out.begin(@intFromEnum(protocol.Request.put_image), protocol.format_z_pixmap);
    try out.card32(session.window);
    try out.card32(session.gc);
    for ([_]i32{ rect.w, rect.h, rect.x, rect.y }) |value| try out.card16(@intCast(value));
    try out.bytes.appendSlice(out.gpa, &.{ 0, session.setup.depth, 0, 0 });
    const image = &session.image;
    for (0..@intCast(rect.h)) |row| {
        const start = (@as(usize, @intCast(rect.y)) + row) * image.width + @as(usize, @intCast(rect.x));
        try out.bytes.appendSlice(out.gpa, std.mem.sliceAsBytes(image.pixels[start..][0..@intCast(rect.w)]));
    }
    try out.end(session.setup.max_request);
}

/// The server copied one `ShmPutImage`; when it has copied them all, a frame asked meanwhile can be drawn.
pub fn completed(session: *Session) Error!void {
    const image = &session.image;
    image.in_flight -|= 1;
    if (image.in_flight > 0 or !image.starved) return;
    image.starved = false;
    try session.queue.append(session.gpa, .redraw);
}

/// MIT-SHM failed on the server (an error of its opcode): the pixels go in the requests from now on, and the whole
/// window is sent again, since what failed was not shown. Errors that follow from the same failure are ignored.
pub fn failed(session: *Session) Error!void {
    const image = &session.image;
    if (!image.shm.usable) return;
    image.shm.usable = false;
    image.segment = 0;
    image.in_flight = 0;
    image.starved = false;
    if (!image.drawn) return;
    try put(session, &.{.{ .x = 0, .y = 0, .w = @intCast(image.width), .h = @intCast(image.height) }});
}

/// Part of the window must be shown again: from the memory when it holds the frame of this size, else drawn.
pub fn expose(session: *Session, rect: commands.Rect) Error!void {
    const image = &session.image;
    const size = session.size();
    if (image.drawn and image.width == size[0] and image.height == size[1]) return put(session, &.{rect});
    try session.queue.append(session.gpa, .redraw);
}
