//! A made-up X server for the tests of the X11 window: the answer to the setup, replies, events and errors as bytes
//! fed to the session, and the requests it sent, read back. Replies answer what the session waits for, by the kind it
//! noted for each request.
const std = @import("std");
const gpa = std.testing.allocator;

const compositor = @import("compositor.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const keyboard = @import("infrastructure/ui/platform/linux/keyboard.zig");
const inputs = @import("infrastructure/ui/platform/x11/input.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const core = @import("infrastructure/ui/platform/xkb/core.zig");
const input = @import("input.zig");

const native = @import("builtin").cpu.arch.endian();

pub const root = 0x100;
pub const visual = 0x21;
pub const id_base = 0x400000;
pub const id_mask = 0x1fffff;
/// MIT-SHM's major opcode and first event, when the server has it.
pub const shm_major = 130;
pub const shm_event = 65;
/// RandR's major opcode, when the server has it.
pub const randr_major = 140;

/// The value of an atom the session asked for.
pub fn atomOf(which: protocol.Atom) u32 {
    return 0x200 + @as(u32, @intFromEnum(which));
}

/// X key codes: Linux's plus 8.
pub const key = struct {
    pub const escape = input.code.escape + 8;
    pub const enter = input.code.enter + 8;
    pub const a = input.code.a + 8;
    pub const dead_tilde = input.code.dead_tilde + 8;
    pub const shift = input.code.shift + 8;
};

pub fn put16(bytes: []u8, at: usize, value: u16) void {
    std.mem.writeInt(u16, bytes[at..][0..2], value, native);
}

pub fn put32(bytes: []u8, at: usize, value: u32) void {
    std.mem.writeInt(u32, bytes[at..][0..4], value, native);
}

pub fn get16(bytes: []const u8, at: usize) u16 {
    return std.mem.readInt(u16, bytes[at..][0..2], native);
}

pub fn get32(bytes: []const u8, at: usize) u32 {
    return std.mem.readInt(u32, bytes[at..][0..4], native);
}

/// What the answer to the setup describes.
pub const Screens = struct {
    status: u8 = 1,
    order: u8 = if (native == .little) 0 else 1,
    count: u8 = 1,
    class: u8 = 4,
    red: u32 = 0xff0000,
    bits_per_pixel: u8 = 32,
    /// The depth of the second format: the screen's (24) or another.
    format_depth: u8 = 24,
    max_request: u16 = 0xffff,
};

/// The answer to the setup: a vendor, the formats of depths 1 and 24, and `count` screens of one depth and one visual.
pub fn setupAnswer(a: std.mem.Allocator, screens: Screens) ![]u8 {
    var bytes: std.ArrayList(u8) = .empty;
    try bytes.appendNTimes(a, 0, 40);
    const head = bytes.items;
    head[0] = screens.status;
    put16(head, 2, 11);
    put32(head, 12, id_base);
    put32(head, 16, id_mask);
    put16(head, 24, 4);
    put16(head, 26, screens.max_request);
    head[28] = screens.count;
    head[29] = 2;
    head[30] = screens.order;
    head[34] = 9;
    head[35] = 10;
    try bytes.appendSlice(a, "Fake");
    try bytes.appendSlice(a, &.{ 1, 1, 32, 0, 0, 0, 0, 0, screens.format_depth, screens.bits_per_pixel, 32, 0, 0, 0, 0, 0 });
    for (0..screens.count) |index| try appendScreen(a, &bytes, screens, @intCast(index));
    put16(bytes.items, 6, @intCast((bytes.items.len - 8) / 4));
    return bytes.items;
}

fn appendScreen(a: std.mem.Allocator, bytes: *std.ArrayList(u8), screens: Screens, index: u32) !void {
    const start = bytes.items.len;
    try bytes.appendNTimes(a, 0, 40 + 8 + 24);
    const screen = bytes.items[start..];
    put32(screen, 0, root + index);
    put16(screen, 20, 1920);
    put16(screen, 22, 1080);
    put16(screen, 24, 508);
    put16(screen, 26, 285);
    put32(screen, 32, visual);
    screen[38] = 24;
    screen[39] = 1;
    screen[40] = 24;
    put16(screen, 42, 1);
    put32(screen, 48, visual);
    screen[52] = screens.class;
    put32(screen, 56, screens.red);
    put32(screen, 60, 0xff00);
    put32(screen, 64, 0xff);
}

/// A reply of `sequence` with 24 bytes of fields (`fields` from byte 8) and `extra` after them.
pub fn reply(a: std.mem.Allocator, sequence: u16, detail: u8, fields: []const u8, extra: []const u8) ![]u8 {
    const padded = extra.len + (4 - extra.len % 4) % 4;
    const bytes = try a.alloc(u8, 32 + padded);
    @memset(bytes, 0);
    bytes[0] = protocol.reply;
    bytes[1] = detail;
    put16(bytes, 2, sequence);
    put32(bytes, 4, @intCast(padded / 4));
    @memcpy(bytes[8..][0..fields.len], fields);
    @memcpy(bytes[32..][0..extra.len], extra);
    return bytes;
}

/// The reply of a `GetProperty`: `value` of type `kind` in `format` bits.
pub fn propertyReply(a: std.mem.Allocator, sequence: u16, kind: u32, format: u8, value: []const u8) ![]u8 {
    var fields: [12]u8 = @splat(0);
    put32(&fields, 0, kind);
    put32(&fields, 8, @intCast(if (format == 0) 0 else value.len / (format / 8)));
    return reply(a, sequence, format, &fields, value);
}

/// An event of `kind`, its other bytes zero.
pub fn event(kind: protocol.Event) [32]u8 {
    return eventCode(@intFromEnum(kind));
}

/// An event by its number (an extension's, or one the window does not know).
pub fn eventCode(code: u8) [32]u8 {
    var bytes: [32]u8 = @splat(0);
    bytes[0] = code;
    return bytes;
}

/// The error `code` of the request `sequence`, whose major opcode was `major`.
pub fn failure(code: u8, sequence: u16, major: u8) [32]u8 {
    var bytes: [32]u8 = @splat(0);
    bytes[1] = code;
    put16(&bytes, 2, sequence);
    bytes[10] = major;
    return bytes;
}

/// A request the session sent: its opcode, its detail byte and all its bytes.
pub const Request = struct { opcode: u8, detail: u8, bytes: []const u8 };

/// The layout of the system: `input.Layout`'s keys, built from the tables the session hands over.
pub const Keys = struct {
    base: input.Layout = .{},
    accept: bool = true,
    /// What the last call was given, and how many there were.
    first: u8 = 0,
    per: u8 = 0,
    keysyms: [8]u32 = @splat(0),
    count: usize = 0,
    per_modifier: u8 = 0,
    modifiers_given: [16]u8 = @splat(0),
    calls: u32 = 0,

    pub fn of(self: *Keys) inputs.Layout {
        const keymap: keyboard.Keymap = .{ .context = self, .loadFn = load, .modifiersFn = modifiers, .keyFn = translate, .composeFn = compose };
        return .{ .keymap = keymap, .mappingFn = mapping };
    }

    fn load(_: *anyopaque, _: i32, _: u32) bool {
        return false;
    }

    fn modifiers(context: *anyopaque, mask: [4]u32) events.Modifiers {
        const self: *Keys = @ptrCast(@alignCast(context));
        return self.base.keymap().modifiersFn(&self.base, mask);
    }

    fn translate(context: *anyopaque, code: u32) keyboard.Translated {
        const self: *Keys = @ptrCast(@alignCast(context));
        return self.base.keymap().keyFn(&self.base, code);
    }

    fn compose(context: *anyopaque, translated: keyboard.Translated) keyboard.Translated {
        const self: *Keys = @ptrCast(@alignCast(context));
        return self.base.keymap().composeFn.?(&self.base, translated);
    }

    fn mapping(context: *anyopaque, given: core.Mapping) bool {
        const self: *Keys = @ptrCast(@alignCast(context));
        self.calls += 1;
        self.first = given.first;
        self.per = given.per;
        self.count = given.keysyms.len;
        self.keysyms = @splat(0);
        const kept = @min(given.keysyms.len, self.keysyms.len);
        @memcpy(self.keysyms[0..kept], given.keysyms[0..kept]);
        self.per_modifier = given.per_modifier;
        self.modifiers_given = @splat(0);
        const bound = @min(given.modifiers.len, self.modifiers_given.len);
        @memcpy(self.modifiers_given[0..bound], given.modifiers[0..bound]);
        return self.accept;
    }
};

/// A monitor RandR lists: where it is on the screen, its size, whether it is the primary one, how many outputs it has.
pub const Monitor = struct { x: i16 = 0, y: i16 = 0, width: u16, height: u16, primary: bool = false, outputs: u16 = 1 };

/// The monitors of a `RRGetMonitors` reply, after its 32 bytes.
pub fn monitorList(a: std.mem.Allocator, monitors: []const Monitor) ![]u8 {
    var bytes: std.ArrayList(u8) = .empty;
    for (monitors) |monitor| {
        const start = bytes.items.len;
        try bytes.appendNTimes(a, 0, 24 + @as(usize, monitor.outputs) * 4);
        const info = bytes.items[start..];
        info[4] = @intFromBool(monitor.primary);
        put16(info, 6, monitor.outputs);
        put16(info, 8, @bitCast(monitor.x));
        put16(info, 10, @bitCast(monitor.y));
        put16(info, 12, monitor.width);
        put16(info, 14, monitor.height);
    }
    return bytes.toOwnedSlice(a);
}

/// How the server answers what the session waits for.
pub const Answers = struct {
    screens: Screens = .{},
    /// MIT-SHM is there, and its version.
    shm: bool = true,
    shm_version: [2]u16 = .{ 1, 2 },
    resources: []const u8 = "Xft.antialias:\t1\nXft.dpi:\t96\n",
    /// The keysyms of `GetKeyboardMapping` (`per` a key, from the first key code), and the key codes of each modifier
    /// of `GetModifierMapping` (`per_modifier` each): Escape and `a`, Shift on code 50 and Lock on 66.
    keysyms: []const u32 = &.{ 0xff1b, 0, 'a', 'A' },
    per: u8 = 2,
    modifiers: []const u8 = &.{ 50, 0, 66, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
    per_modifier: u8 = 2,
    /// RandR is there, its version, and the monitors it lists. With none, the window opens on the whole screen.
    randr: bool = false,
    randr_version: [2]u32 = .{ 1, 5 },
    monitors: []const Monitor = &.{},
};

pub const Fixture = struct {
    memory: compositor.Memory,
    files: input.Files,
    keys: Keys,
    session: sessions.Session,
    arena: std.heap.ArenaAllocator,
    answers: Answers,

    /// In place: the session points to the memory, the files and the keys.
    pub fn init(self: *Fixture) void {
        self.initWith(.{ .title = "dracma", .app_id = "app" });
    }

    pub fn initWith(self: *Fixture, options: sessions.Options) void {
        self.memory = .{ .gpa = gpa };
        self.files = .{};
        self.keys = .{};
        self.answers = .{};
        const system: sessions.System = .{ .memory = self.memory.source(), .files = self.files.files(), .layout = self.keys.of() };
        self.session = .init(gpa, system, options);
        self.arena = .init(gpa);
    }

    pub fn deinit(self: *Fixture) void {
        self.session.deinit();
        self.files.deinit();
        self.arena.deinit();
    }

    /// Started, set up, every reply given: the window is made and its size told.
    pub fn boot(self: *Fixture) !void {
        try self.session.start();
        self.clear();
        try self.setUp();
        try self.answer();
        self.clear();
    }

    /// The answer to the setup, from `answers.screens`.
    pub fn setUp(self: *Fixture) !void {
        try self.session.feed(try setupAnswer(self.arena.allocator(), self.answers.screens));
    }

    /// Answers what the session waits for, until it waits for nothing (a paste aside).
    pub fn answer(self: *Fixture) !void {
        while (self.session.pending.items.len > 0) {
            const first = self.session.pending.items[0];
            if (first.kind == .paste) return;
            try self.feed(try self.replyTo(first.sequence, first.kind));
        }
    }

    /// Answers the first request the session waits for.
    pub fn answerFirst(self: *Fixture) !void {
        const first = self.session.pending.items[0];
        try self.feed(try self.replyTo(first.sequence, first.kind));
    }

    fn replyTo(self: *Fixture, sequence: u16, kind: sessions.Kind) ![]u8 {
        const a = self.arena.allocator();
        var fields: [24]u8 = @splat(0);
        switch (kind) {
            .atom => |which| put32(&fields, 0, atomOf(which)),
            .shm => fields[0..3].* = .{ @intFromBool(self.answers.shm), shm_major, shm_event },
            .shm_version => {
                put16(&fields, 0, self.answers.shm_version[0]);
                put16(&fields, 2, self.answers.shm_version[1]);
            },
            .resources => return propertyReply(a, sequence, protocol.atom_string, 8, self.answers.resources),
            .keysyms => {
                var data: std.ArrayList(u8) = .empty;
                for (self.answers.keysyms) |sym| {
                    var word: [4]u8 = undefined;
                    put32(&word, 0, sym);
                    try data.appendSlice(a, &word);
                }
                return reply(a, sequence, self.answers.per, &fields, data.items);
            },
            .modifier_map => return reply(a, sequence, self.answers.per_modifier, &fields, self.answers.modifiers),
            .paste => {},
            .randr => fields[0..2].* = .{ @intFromBool(self.answers.randr), randr_major },
            .randr_version => {
                put32(&fields, 0, self.answers.randr_version[0]);
                put32(&fields, 4, self.answers.randr_version[1]);
            },
            .monitors => {
                put32(&fields, 4, @intCast(self.answers.monitors.len));
                return reply(a, sequence, 0, &fields, try monitorList(a, self.answers.monitors));
            },
        }
        return reply(a, sequence, 0, &fields, "");
    }

    pub fn feed(self: *Fixture, bytes: []const u8) !void {
        try self.session.feed(bytes);
    }

    /// The requests sent since the last look; the descriptors sent with them are forgotten.
    pub fn requests(self: *Fixture) ![]const Request {
        var list: std.ArrayList(Request) = .empty;
        const bytes = try self.arena.allocator().dupe(u8, self.session.out.bytes.items);
        var at: usize = 0;
        while (at < bytes.len) {
            const size = @as(usize, get16(bytes, at + 2)) * 4;
            try list.append(self.arena.allocator(), .{ .opcode = bytes[at], .detail = bytes[at + 1], .bytes = bytes[at..][0..size] });
            at += size;
        }
        self.clear();
        return list.items;
    }

    /// The opcodes of the requests sent since the last look.
    pub fn opcodes(self: *Fixture) ![]const u8 {
        const sent = try self.requests();
        const codes = try self.arena.allocator().alloc(u8, sent.len);
        for (sent, codes) |request, *code| code.* = request.opcode;
        return codes;
    }

    pub fn clear(self: *Fixture) void {
        self.session.out.clear();
    }

    /// The events for the app, in order.
    pub fn drain(self: *Fixture) ![]const events.Event {
        var list: std.ArrayList(events.Event) = .empty;
        while (self.session.pop()) |item| try list.append(self.arena.allocator(), item);
        return list.items;
    }
};

pub fn op(request: protocol.Request) u8 {
    return @intFromEnum(request);
}
