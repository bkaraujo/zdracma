//! The clipboard, through X selections (`CLIPBOARD`). Copying makes the window the selection's owner and keeps the
//! text; whoever asks for it (`SelectionRequest`) gets it written in a property of its window and is told so
//! (`SelectionNotify`). Pasting asks the owner to write it in a property of this window, then reads it from there.
//! Not done: the incremental transfer (`INCR`) of texts too big for one request; they are refused, or pasted empty.
const std = @import("std");

const shared = @import("infrastructure/ui/platform/linux/clipboard.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const Error = sessions.Error;
const Session = sessions.Session;
const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// Both sides of the clipboard, kept by the session, which owns the two texts.
pub const Clipboard = struct {
    /// What the app copied, while the window owns the selection.
    own: std.ArrayList(u8) = .empty,
    owner: bool = false,
    /// A paste was asked and has not come yet.
    asking: bool = false,
    /// The text of the last paste: the app reads it until it asks again.
    pasted: std.ArrayList(u8) = .empty,
    /// When the paste asked is given up: null until the first `tick` after.
    until: ?i64 = null,
    /// The time the driver last said.
    now: i64 = 0,
};

/// The time is `now`: a paste the owner does not answer ends with nothing, and the next one may be asked.
pub fn tick(session: *Session, now: i64) Error!void {
    const clipboard = &session.clipboard;
    clipboard.now = now;
    if (!clipboard.asking) return;
    const until = clipboard.until orelse {
        clipboard.until = now + shared.patience_ms;
        return;
    };
    if (now >= until) try pasted(session, "");
}

/// When `tick` gives up the paste asked, null when none is; right away when the wait is still to start.
pub fn deadline(clipboard: *const Clipboard) ?i64 {
    if (!clipboard.asking) return null;
    return clipboard.until orelse clipboard.now;
}

pub fn deinit(session: *Session) void {
    session.clipboard.own.deinit(session.gpa);
    session.clipboard.pasted.deinit(session.gpa);
}

/// `text` becomes the clipboard's.
pub fn copy(session: *Session, text: []const u8) Error!bool {
    const clipboard = &session.clipboard;
    clipboard.own.clearRetainingCapacity();
    try clipboard.own.appendSlice(session.gpa, text);
    clipboard.owner = true;
    _ = try session.out.begin(@intFromEnum(protocol.Request.set_selection_owner), 0);
    for ([_]u32{ session.window, session.atom(.clipboard), session.time }) |value| try session.out.card32(value);
    try session.out.end(session.setup.max_request);
    return true;
}

/// Asks the owner for the text; a `paste` event brings it. Asking while waiting does nothing.
pub fn paste(session: *Session) Error!void {
    if (session.clipboard.asking) return;
    session.clipboard.asking = true;
    session.clipboard.until = null;
    _ = try session.out.begin(@intFromEnum(protocol.Request.convert_selection), 0);
    const fields = [_]u32{ session.window, session.atom(.clipboard), session.atom(.utf8_string), session.atom(.paste), session.time };
    for (fields) |value| try session.out.card32(value);
    try session.out.end(session.setup.max_request);
}

/// Another client owns the selection now.
pub fn clear(session: *Session, bytes: []const u8) void {
    if (wire.read32(bytes, 12) != session.atom(.clipboard)) return;
    session.clipboard.owner = false;
    session.clipboard.own.clearRetainingCapacity();
}

/// The owner answered the paste: the text is read from the property it was written in; nothing was when it is none.
pub fn notified(session: *Session, bytes: []const u8) Error!void {
    if (!session.clipboard.asking) return;
    const property = wire.read32(bytes, 20);
    if (property == protocol.atom_none) return pasted(session, "");
    const sequence = try session.out.begin(@intFromEnum(protocol.Request.get_property), 1);
    for ([_]u32{ session.window, property, protocol.atom_none, 0, max_words }) |value| try session.out.card32(value);
    try session.out.end(session.setup.max_request);
    try session.expect(sequence, .paste);
}

/// The longest text asked of a property, in words: the rest is left.
const max_words = shared.most / 4;

/// The reply of the property: its text, or empty when it came incrementally.
pub fn read(session: *Session, reply: []const u8) Error!void {
    const value = sessions.propertyValue(reply);
    // Given up while the reply came.
    if (!session.clipboard.asking) return;
    if (wire.read32(reply, 8) == session.atom(.incr)) return pasted(session, "");
    try pasted(session, shared.whole(value));
}

fn pasted(session: *Session, text: []const u8) Error!void {
    const clipboard = &session.clipboard;
    clipboard.asking = false;
    clipboard.pasted.clearRetainingCapacity();
    try clipboard.pasted.appendSlice(session.gpa, text);
    try session.queue.append(session.gpa, .{ .paste = clipboard.pasted.items });
}

/// Another client asks for the selection: the text in the type it asks, or the list of types, written in its property;
/// then it is told, with no property when there was nothing to give.
pub fn requested(session: *Session, bytes: []const u8) Error!void {
    const requestor = wire.read32(bytes, 12);
    const selection = wire.read32(bytes, 16);
    const target = wire.read32(bytes, 20);
    const asked = wire.read32(bytes, 24);
    const property = if (asked == protocol.atom_none) target else asked;
    const given = session.clipboard.owner and selection == session.atom(.clipboard) and try give(session, requestor, target, property);
    _ = try session.out.begin(@intFromEnum(protocol.Request.send_event), 0);
    try session.out.card32(requestor);
    try session.out.card32(0);
    try session.out.bytes.appendSlice(session.gpa, &.{ @intFromEnum(protocol.Event.selection_notify), 0, 0, 0 });
    const answer = [_]u32{ wire.read32(bytes, 4), requestor, selection, target, if (given) property else protocol.atom_none };
    for (answer) |value| try session.out.card32(value);
    try session.out.data(&@as([8]u8, @splat(0)));
    try session.out.end(session.setup.max_request);
}

/// Writes what `target` asks; false for a type there is not, or a text too long for a request.
fn give(session: *Session, requestor: u32, target: u32, property: u32) Error!bool {
    if (target == session.atom(.targets)) {
        const types = [_]u32{
            session.atom(.targets), session.atom(.utf8_string), session.atom(.text_plain),
            protocol.atom_string,   session.atom(.text),
        };
        try change(session, .{ requestor, property, protocol.atom_atom }, 32, std.mem.sliceAsBytes(&types));
        return true;
    }
    const texts = [_]u32{ session.atom(.utf8_string), session.atom(.text_plain), protocol.atom_string, session.atom(.text) };
    if (std.mem.indexOfScalar(u32, &texts, target) == null) return false;
    const kind = if (target == session.atom(.text)) session.atom(.utf8_string) else target;
    const text = session.clipboard.own.items;
    if (change_header + text.len > @as(usize, session.setup.max_request) * 4) return false;
    try change(session, .{ requestor, property, kind }, 8, text);
    return true;
}

/// The bytes of a `ChangeProperty` before its value.
const change_header = 24;

/// `ChangeProperty`: `what` is the window, the property and its type; `format` is 8 or 32 bits.
pub fn change(session: *Session, what: [3]u32, format: u8, value: []const u8) Error!void {
    _ = try session.out.begin(@intFromEnum(protocol.Request.change_property), protocol.property_replace);
    for (what) |field| try session.out.card32(field);
    try session.out.bytes.appendSlice(session.gpa, &.{ format, 0, 0, 0 });
    try session.out.card32(@intCast(value.len / (format / 8)));
    try session.out.data(value);
    try session.out.end(session.setup.max_request);
}
