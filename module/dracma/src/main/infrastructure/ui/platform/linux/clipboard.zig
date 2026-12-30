//! The clipboard, through `wl_data_device`: what the app copies is offered as text (`copy`) and written to whoever
//! asks for it; what the app pastes (`paste`) is the text of the selection, read from a pipe the driver watches
//! (`pasteData`, `pasteDone`). Dragging and dropping is not taken: an offer that comes with it is let go.
const std = @import("std");

const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const sessions = @import("infrastructure/ui/platform/linux/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");

/// The descriptors the clipboard opens, writes and closes: `system.zig` in the program, a fake in the tests.
pub const Files = struct {
    context: *anyopaque,
    closeFn: *const fn (context: *anyopaque, fd: i32) void,
    /// A pipe: the end to read and the end to write.
    pipeFn: *const fn (context: *anyopaque) error{PipeFailed}![2]i32,
    /// All of `bytes` into `fd`, then closes it; a reader that went away is not an error.
    writeFn: *const fn (context: *anyopaque, fd: i32, bytes: []const u8) void,

    pub fn close(self: Files, fd: i32) void {
        self.closeFn(self.context, fd);
    }
};

/// An offer of the compositor, and the best type of text it has (an index of `protocol.text_types`).
const Offer = struct { id: u32 = 0, kind: ?usize = null };

/// The clipboard of the session; `source` is the `wl_data_source` of what the app copied, 0 for none.
pub const Clipboard = struct {
    /// What the app copied, while its source is the selection.
    own: std.ArrayList(u8) = .empty,
    source: u32 = 0,
    /// The offer described last, and the one that is the selection.
    offer: Offer = .{},
    selection: Offer = .{},
    /// The end of the pipe being read for a paste, and what came from it.
    reading: ?i32 = null,
    pasted: std.ArrayList(u8) = .empty,
    /// When the paste being read is given up, if nothing else comes of it: null until the first `tick` after.
    until: ?i64 = null,
    /// The time the driver last said.
    now: i64 = 0,
};

/// How long a paste waits for the program that has the text, from the last thing it sent.
pub const patience_ms = 3_000;
/// The most bytes pasted: the rest is left.
pub const most = 1 << 20;

/// `text` without the start of a character its end may hold, where it was cut.
pub fn whole(text: []const u8) []const u8 {
    var end = text.len;
    while (end > 0 and text.len - end < 3 and text[end - 1] & 0xC0 == 0x80) end -= 1;
    if (end == 0) return text;
    const size = std.unicode.utf8ByteSequenceLength(text[end - 1]) catch return text;
    return if (end - 1 + size > text.len) text[0 .. end - 1] else text;
}

/// The time is `now`: a paste that waited too long ends with nothing, and the next one may be asked.
pub fn tick(session: *Session, now: i64) Error!void {
    const board = &session.clipboard;
    board.now = now;
    if (board.reading == null) return;
    const until = board.until orelse {
        board.until = now + patience_ms;
        return;
    };
    if (now < until) return;
    board.pasted.clearRetainingCapacity();
    try pasteDone(session);
}

/// When `tick` gives up the paste being read, null when none is; right away when the wait is still to start.
pub fn deadline(board: *const Clipboard) ?i64 {
    if (board.reading == null) return null;
    return board.until orelse board.now;
}

pub fn deinit(session: *Session) void {
    const board = &session.clipboard;
    if (board.reading) |fd| session.system.files.close(fd);
    board.own.deinit(session.gpa);
    board.pasted.deinit(session.gpa);
}

pub fn onDevice(session: *Session, opcode: u16, args: *wire.Args) Error!void {
    switch (@as(protocol.DataDevice, @enumFromInt(opcode))) {
        .data_offer => {
            const id = try args.uint();
            try session.objects.adopt(id, .data_offer);
            if (session.clipboard.offer.id != 0) try drop(session, session.clipboard.offer.id);
            session.clipboard.offer = .{ .id = id };
        },
        .enter => {
            for (0..4) |_| _ = try args.uint();
            try dragged(session, try args.uint());
        },
        .selection => try select(session, try args.uint()),
        else => {},
    }
}

/// An offer made to drag something over the window: it is not taken.
fn dragged(session: *Session, id: u32) Error!void {
    if (id == 0 or id != session.clipboard.offer.id) return;
    session.clipboard.offer = .{};
    try drop(session, id);
}

/// The selection is now offer `id` (0: there is none); the one before is let go.
fn select(session: *Session, id: u32) Error!void {
    const board = &session.clipboard;
    const before = board.selection.id;
    if (before != 0 and before != id) try drop(session, before);
    if (id == board.offer.id) {
        board.selection = board.offer;
        board.offer = .{};
        return;
    }
    if (id != before) board.selection = .{ .id = id };
}

fn drop(session: *Session, id: u32) Error!void {
    try session.out.send(id, protocol.data_offer_destroy, .{});
    session.objects.remove(id);
}

pub fn onOffer(session: *Session, id: u32, opcode: u16, args: *wire.Args) Error!void {
    if (opcode != protocol.data_offer_offer) return;
    const kind = textType(try args.string()) orelse return;
    const offer = &session.clipboard.offer;
    if (offer.id != id) return;
    offer.kind = @min(kind, offer.kind orelse kind);
}

fn textType(mime: []const u8) ?usize {
    for (protocol.text_types, 0..) |known, index| {
        if (std.mem.eql(u8, known, mime)) return index;
    }
    return null;
}

/// The source of what the app copied: someone asks for it, or another selection took its place.
pub fn onSource(session: *Session, id: u32, opcode: u16, args: *wire.Args) Error!void {
    const board = &session.clipboard;
    switch (@as(protocol.DataSource, @enumFromInt(opcode))) {
        .send => {
            _ = try args.string();
            const fd = try args.fd();
            if (id != board.source) return session.system.files.close(fd);
            session.system.files.writeFn(session.system.files.context, fd, board.own.items);
        },
        .cancelled => {
            try session.out.send(id, protocol.data_source_destroy, .{});
            if (id != board.source) return;
            board.source = 0;
            board.own.clearRetainingCapacity();
        },
        else => {},
    }
}

/// `text` becomes the clipboard's, offered as text; false when the compositor has no clipboard.
pub fn copy(session: *Session, text: []const u8) Error!bool {
    const device = session.ids.get(.data_device);
    if (device == 0) return false;
    const board = &session.clipboard;
    board.own.clearRetainingCapacity();
    try board.own.appendSlice(session.gpa, text);
    const source = try session.objects.create(.data_source);
    errdefer session.objects.remove(source);
    try session.out.send(session.ids.get(.data_device_manager), protocol.data_device_manager_create_source, .{source});
    board.source = source;
    for (protocol.text_types) |kind| try session.out.send(source, protocol.data_source_offer, .{kind});
    try session.out.send(device, protocol.data_device_set_selection, .{ source, session.input_serial });
    return true;
}

/// Asks for the text of the clipboard: a `paste` event brings it, at once when it is the app's own or there is none,
/// after `pasteDone` when another program has it. Nothing is asked while a paste is being read.
pub fn paste(session: *Session) Error!void {
    const board = &session.clipboard;
    if (board.reading != null) return;
    if (board.source != 0) return deliver(session, board.own.items);
    const kind = board.selection.kind orelse return deliver(session, "");
    const ends = session.system.files.pipeFn(session.system.files.context) catch return deliver(session, "");
    try session.out.send(board.selection.id, protocol.data_offer_receive, .{ protocol.text_types[kind], wire.Fd{ .fd = ends[1] } });
    board.reading = ends[0];
    board.until = null;
    board.pasted.clearRetainingCapacity();
}

fn deliver(session: *Session, text: []const u8) Error!void {
    const board = &session.clipboard;
    if (text.ptr != board.pasted.items.ptr) {
        board.pasted.clearRetainingCapacity();
        try board.pasted.appendSlice(session.gpa, text);
    }
    try session.queue.append(session.gpa, .{ .paste = board.pasted.items });
}

/// Bytes read from the pipe of a paste; the app gets the first `most` as soon as they came.
pub fn pasteData(session: *Session, bytes: []const u8) Error!void {
    const board = &session.clipboard;
    const room = most - board.pasted.items.len;
    try board.pasted.appendSlice(session.gpa, bytes[0..@min(bytes.len, room)]);
    board.until = null;
    if (bytes.len < room) return;
    board.pasted.items.len = whole(board.pasted.items).len;
    try pasteDone(session);
}

/// The pipe of a paste reached its end (or failed): the app gets what came.
pub fn pasteDone(session: *Session) Error!void {
    const board = &session.clipboard;
    const fd = board.reading orelse return;
    board.reading = null;
    session.system.files.close(fd);
    try deliver(session, board.pasted.items);
}
