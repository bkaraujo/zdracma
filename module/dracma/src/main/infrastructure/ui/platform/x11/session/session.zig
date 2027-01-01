//! The functions of `platform/x11/session`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const events = @import("infrastructure/ui/platform/event.zig");
const clipboards = @import("infrastructure/ui/platform/x11/clipboard.zig");
const images = @import("infrastructure/ui/platform/x11/image.zig");
const inputs = @import("infrastructure/ui/platform/x11/input.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const Atom = protocol.Atom;
const randrs = @import("infrastructure/ui/platform/x11/randr.zig");
const types = @import("infrastructure/ui/platform/x11/session/types.zig");
const Error = types.Error;
const Kind = types.Kind;
const Options = types.Options;
const Session = types.Session;
const System = types.System;
const setups = @import("infrastructure/ui/platform/x11/setup.zig");
const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// The value of a `GetProperty` reply: its bytes, as many as it says (and the reply has).
pub fn propertyValue(reply: []const u8) []const u8 {
    const length = @as(usize, wire.read32(reply, 16)) * (reply[1] / 8);
    return reply[32..][0..@min(length, reply.len - 32)];
}

pub fn init(gpa: Allocator, system: System, options: Options) Session {
    return .{ .gpa = gpa, .options = options, .system = system, .out = .{ .gpa = gpa }, .inbox = .{ .gpa = gpa } };
}

pub fn deinit(self: *Session) void {
    images.deinit(self);
    clipboards.deinit(self);
    self.input.keysyms.deinit(self.gpa);
    self.pending.deinit(self.gpa);
    self.queue.deinit(self.gpa);
    self.inbox.deinit();
    self.out.deinit();
}

/// The setup request: the first thing the server reads.
pub fn start(self: *Session) Error!void {
    try setups.request(&self.out, self.options.cookie);
}

/// The next event for the app, in order.
pub fn pop(self: *Session) ?events.Event {
    if (self.queue.items.len == 0) return null;
    return self.queue.orderedRemove(0);
}

/// Bytes read from the socket: every message in them is handled. A key released at the end of them is told.
pub fn feed(self: *Session, data: []const u8) Error!void {
    try self.inbox.feed(data);
    while (true) {
        const first = !self.inbox.setup_done;
        const message = self.inbox.next() orelse break;
        if (first) try onSetup(self, message) else try dispatch(self, message);
    }
    try inputs.flushRelease(self);
}

/// `text` becomes the clipboard's.
pub fn copy(self: *Session, text: []const u8) Error!bool {
    return clipboards.copy(self, text);
}

/// Asks for the clipboard's text, which a `paste` event brings.
pub fn paste(self: *Session) Error!void {
    try clipboards.paste(self);
}

/// The time is `now`, in milliseconds of the driver's clock: a paste nobody answers is given up.
pub fn tick(self: *Session, now: i64) Error!void {
    try clipboards.tick(self, now);
}

/// When `tick` has something to do, null when nothing.
pub fn deadline(self: *const Session) ?i64 {
    return clipboards.deadline(&self.clipboard);
}

/// The window's size in pixels.
pub fn size(self: *const Session) [2]u32 {
    return self.geometry;
}

pub fn atom(self: *const Session, which: Atom) u32 {
    return self.atoms.get(which);
}

/// The reply of request `sequence` answers `kind`.
pub fn expect(self: *Session, sequence: u16, kind: Kind) Error!void {
    try self.pending.append(self.gpa, .{ .sequence = sequence, .kind = kind });
}

fn onSetup(self: *Session, answer: []const u8) Error!void {
    self.setup = try setups.parse(answer, self.options.screen);
    self.ids = .{ .base = self.setup.id_base, .mask = self.setup.id_mask };
    for (std.enums.values(Atom)) |which| {
        const sequence = try request(self, .intern_atom, 0, &.{});
        try self.out.card16(@intCast(which.name().len));
        try self.out.card16(0);
        try self.out.data(which.name());
        try finish(self, sequence, .{ .atom = which });
    }
    try extension(self, "MIT-SHM", .shm);
    try extension(self, randrs.extension_name, .randr);
    try getProperty(self, protocol.atom_resource_manager, protocol.atom_string, .resources);
    self.waiting = @intCast(std.enums.values(Atom).len + 3);
}

/// Whether the server has the extension `name`, and its opcode.
fn extension(self: *Session, name_of: []const u8, kind: Kind) Error!void {
    const sequence = try request(self, .query_extension, 0, &.{});
    try self.out.card16(@intCast(name_of.len));
    try self.out.card16(0);
    try self.out.data(name_of);
    try finish(self, sequence, kind);
}

/// Opens a request of the core protocol with its first fields.
pub fn request(self: *Session, opcode: protocol.Request, detail: u8, fields: []const u32) Error!u16 {
    const sequence = try self.out.begin(@intFromEnum(opcode), detail);
    for (fields) |field| try self.out.card32(field);
    return sequence;
}

/// Closes a request that has a reply.
fn finish(self: *Session, sequence: u16, kind: Kind) Error!void {
    try self.out.end(self.setup.max_request);
    try self.expect(sequence, kind);
}

/// Of the root window, as `type`.
fn getProperty(self: *Session, property: u32, kind: u32, then: Kind) Error!void {
    const sequence = try request(self, .get_property, 0, &.{ self.setup.root, property, kind, 0, 1 << 16 });
    try finish(self, sequence, then);
}

/// The keyboard's tables: the keysyms of every key code, then the key codes of each modifier.
fn keyboardMapping(self: *Session) Error!void {
    const codes = self.setup.keycodes;
    const sequence = try request(self, .get_keyboard_mapping, 0, &.{});
    try self.out.data(&.{ codes[0], codes[1] -| codes[0] +| 1, 0, 0 });
    try finish(self, sequence, .keysyms);
    try finish(self, try request(self, .get_modifier_mapping, 0, &.{}), .modifier_map);
}

fn dispatch(self: *Session, message: []const u8) Error!void {
    const code = message[0] & 0x7f;
    if (code != @intFromEnum(protocol.Event.key_press)) try inputs.flushRelease(self);
    if (code == protocol.reply_error) return onError(self, message);
    if (code == protocol.reply) return onReply(self, message);
    const shm = self.image.shm;
    if (shm.major != 0 and code == shm.event) return images.completed(self);
    try onEvent(self, @enumFromInt(code), message);
}

fn onEvent(self: *Session, kind: protocol.Event, bytes: []const u8) Error!void {
    switch (kind) {
        .key_press, .key_release, .button_press, .button_release, .motion_notify => try inputs.on(self, kind, bytes),
        .enter_notify, .leave_notify, .focus_in, .focus_out => try inputs.on(self, kind, bytes),
        .expose => try images.expose(self, .{
            .x = wire.read16(bytes, 8),
            .y = wire.read16(bytes, 10),
            .w = wire.read16(bytes, 12),
            .h = wire.read16(bytes, 14),
        }),
        .configure_notify => try configured(self, wire.read16(bytes, 20), wire.read16(bytes, 22)),
        .selection_clear => clipboards.clear(self, bytes),
        .selection_request => try clipboards.requested(self, bytes),
        .selection_notify => try clipboards.notified(self, bytes),
        .client_message => try clientMessage(self, bytes),
        .mapping_notify => if (bytes[4] != protocol.mapping_pointer) try keyboardMapping(self),
        _ => {},
    }
}

/// The window manager asks the window to close.
fn clientMessage(self: *Session, bytes: []const u8) Error!void {
    if (wire.read32(bytes, 8) != self.atom(.wm_protocols) or wire.read32(bytes, 12) != self.atom(.wm_delete_window)) return;
    try self.queue.append(self.gpa, .close);
}

fn configured(self: *Session, width: u16, height: u16) Error!void {
    if (width == self.geometry[0] and height == self.geometry[1]) return;
    self.geometry = .{ width, height };
    try self.queue.append(self.gpa, .{ .configure = configure(self) });
}

fn configure(self: *const Session) events.Configure {
    return .{ .width = self.geometry[0], .height = self.geometry[1], .scale = self.scale, .client_decoration = false };
}

/// The request a reply or an error answers, taken out of the list; null for one not asked for.
fn take(self: *Session, sequence: u16) ?Kind {
    for (self.pending.items, 0..) |item, at| {
        if (item.sequence != sequence) continue;
        _ = self.pending.orderedRemove(at);
        return item.kind;
    }
    return null;
}

/// An error of MIT-SHM turns it off; one of a request about another client's selection, or of reading a paste,
/// ends that only. Any other ends the session.
fn onError(self: *Session, bytes: []const u8) Error!void {
    const kind = take(self, wire.read16(bytes, 2));
    const major = bytes[10];
    if (self.image.shm.major != 0 and major == self.image.shm.major) return images.failed(self);
    if (self.randr.major != 0 and major == self.randr.major) return answered(self);
    const minor_ones = [_]protocol.Request{ .change_property, .send_event, .convert_selection };
    for (minor_ones) |minor| {
        if (major == @intFromEnum(minor)) return;
    }
    if (kind) |known| {
        if (known == .paste) return clipboards.read(self, &empty_reply);
    }
    self.failure = .{ bytes[1], major };
    return error.ProtocolError;
}

pub fn onReply(self: *Session, reply: []const u8) Error!void {
    const kind = take(self, wire.read16(reply, 2)) orelse return;

    const properties = @import("infrastructure/ui/platform/x11/properties.zig");
    switch (kind) {
        .atom => |which| self.atoms.set(which, wire.read32(reply, 8)),
        .shm => try onShm(self, reply),
        .shm_version => self.image.shm.usable = wire.read16(reply, 8) > 1 or wire.read16(reply, 10) >= 2,
        .resources => self.scale = properties.scale(propertyValue(reply)),
        .keysyms => try inputs.keysyms(self, reply),
        .modifier_map => inputs.modifierMapping(self, reply),
        .paste => return clipboards.read(self, reply),
        .randr, .randr_version, .monitors => try randrs.onReply(self, kind, reply),
    }
    try answered(self);
}

/// A reply (or the error of RandR) the window waited for came: the window is made after the last one.
fn answered(self: *Session) Error!void {
    if (self.waiting == 0) return;
    self.waiting -= 1;
    if (self.waiting == 0) try createWindow(self);
}

/// MIT-SHM is there: its version says whether it takes memory as a descriptor (1.2).
fn onShm(self: *Session, reply: []const u8) Error!void {
    if (reply[8] == 0) return;
    self.image.shm = .{ .major = reply[9], .event = reply[10] };
    const sequence = try self.out.begin(reply[9], protocol.shm_query_version);
    try finish(self, sequence, .shm_version);
    self.waiting += 1;
}

fn createWindow(self: *Session) Error!void {
    const cursor = try makeCursor(self);
    self.window = try self.ids.make();
    const place = randrs.window(self);
    self.geometry = .{ place.width, place.height };
    const values = [_]u32{ protocol.gravity_north_west, protocol.event_mask, cursor };
    const mask = protocol.cw_bit_gravity | protocol.cw_event_mask | protocol.cw_cursor;
    _ = try request(self, .create_window, self.setup.depth, &.{ self.window, self.setup.root });
    for ([_]i32{ place.x, place.y }) |at| try self.out.card16(@bitCast(@as(i16, @intCast(at))));
    for (self.geometry) |side| try self.out.card16(@intCast(side));
    try self.out.card16(0);
    try self.out.card16(protocol.window_class_input_output);
    for ([_]u32{ self.setup.visual, mask } ++ values) |value| try self.out.card32(value);
    try self.out.end(self.setup.max_request);
    self.gc = try self.ids.make();
    _ = try request(self, .create_gc, 0, &.{ self.gc, self.window, 0 });
    try self.out.end(self.setup.max_request);
    try name(self);
    const hints = randrs.normalHints(place);
    const what = [3]u32{ self.window, protocol.atom_wm_normal_hints, protocol.atom_wm_size_hints };
    try clipboards.change(self, what, 32, std.mem.sliceAsBytes(&hints));
    _ = try request(self, .map_window, 0, &.{self.window});
    try self.out.end(self.setup.max_request);
    try keyboardMapping(self);
    try self.queue.append(self.gpa, .{ .configure = configure(self) });
}

/// The arrow of the cursor font: the root window's pointer would be shown otherwise (an X with no window manager).
fn makeCursor(self: *Session) Error!u32 {
    const font = try self.ids.make();
    _ = try request(self, .open_font, 0, &.{font});
    try self.out.card16(protocol.cursor_font.len);
    try self.out.card16(0);
    try self.out.data(protocol.cursor_font);
    try self.out.end(self.setup.max_request);
    const cursor = try self.ids.make();
    _ = try request(self, .create_glyph_cursor, 0, &.{ cursor, font, font });
    const glyph = protocol.cursor_left_ptr;
    for ([_]u16{ glyph, glyph + 1, 0, 0, 0, 0xffff, 0xffff, 0xffff }) |value| try self.out.card16(value);
    try self.out.end(self.setup.max_request);
    return cursor;
}

/// The title (Latin-1 and UTF-8), the class the desktop groups windows by, and closing through the window manager.
pub fn name(self: *Session) Error!void {
    const title = self.options.title;
    try clipboards.change(self, .{ self.window, protocol.atom_wm_name, protocol.atom_string }, 8, title);
    try clipboards.change(self, .{ self.window, self.atom(.net_wm_name), self.atom(.utf8_string) }, 8, title);
    var class: std.ArrayList(u8) = .empty;
    defer class.deinit(self.gpa);
    try class.print(self.gpa, "{s}\x00{s}\x00", .{ title, self.options.app_id });
    try clipboards.change(self, .{ self.window, protocol.atom_wm_class, protocol.atom_string }, 8, class.items);
    const delete = [_]u32{self.atom(.wm_delete_window)};
    try clipboards.change(self, .{ self.window, self.atom(.wm_protocols), protocol.atom_atom }, 32, std.mem.sliceAsBytes(&delete));
    const icon = self.options.icon;
    // One that does not fit a request is left out: the window opens without it.
    if (icon.len == 0 or icon.len + change_words > self.setup.max_request) return;
    try clipboards.change(self, .{ self.window, self.atom(.net_wm_icon), protocol.atom_cardinal }, 32, std.mem.sliceAsBytes(icon));
}

/// The words of a `ChangeProperty` before its value.
const change_words = 6;

/// A property reply with nothing in it.
const empty_reply: [32]u8 = @splat(0);
