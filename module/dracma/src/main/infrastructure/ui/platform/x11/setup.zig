//! Opening the conversation with the X server: where it is (`DISPLAY`), the cookie that lets the client in (the
//! `Xauthority` file), the setup request and what the server answers (the ids the client may make, the screen, its
//! visual). All on bytes: the files and the socket are `system.zig`'s.
const std = @import("std");
const Allocator = std.mem.Allocator;

const wire = @import("infrastructure/ui/platform/x11/wire.zig");

/// This machine's byte order, as the setup request says it ('l' or 'B') and as the server's answer says it (0 or 1).
const byte_order: u8 = switch (@import("builtin").cpu.arch.endian()) {
    .little => 'l',
    .big => 'B',
};
const image_order: u8 = switch (@import("builtin").cpu.arch.endian()) {
    .little => 0,
    .big => 1,
};

/// The server of `DISPLAY` on this machine: its number (`:0` is 0), and the screen.
pub const Address = struct { number: u32, screen: u32 = 0 };

/// `:N`, `:N.S`, `unix:N` or `localhost:N` (all the same local socket); null for another machine or what is not one.
pub fn parseDisplay(display: []const u8) ?Address {
    const colon = std.mem.lastIndexOfScalar(u8, display, ':') orelse return null;
    const host = display[0..colon];
    const local = host.len == 0 or std.mem.eql(u8, host, "unix") or std.mem.eql(u8, host, "localhost");
    if (!local) return null;
    const rest = display[colon + 1 ..];
    const dot = std.mem.indexOfScalar(u8, rest, '.') orelse rest.len;
    const number = std.fmt.parseInt(u32, rest[0..dot], 10) catch return null;
    if (dot == rest.len) return .{ .number = number };
    const screen = std.fmt.parseInt(u32, rest[dot + 1 ..], 10) catch return null;
    return .{ .number = number, .screen = screen };
}

/// The one authentication this client knows, as the setup request and the `Xauthority` file name it.
pub const cookie_name = "MIT-MAGIC-COOKIE-1";
/// `Xauthority` families: a local socket of a named machine, and any.
const family_local = 256;
const family_wild = 65535;

/// The `MIT-MAGIC-COOKIE-1` of display `number` on machine `host` in the bytes of an `Xauthority` file; null when it
/// has none (the server may need none). The cookie is a slice of `file`.
pub fn findCookie(file: []const u8, host: []const u8, number: u32) ?[]const u8 {
    var at: usize = 0;
    while (at + 2 <= file.len) {
        const family = std.mem.readInt(u16, file[at..][0..2], .big);
        at += 2;
        const fields = readFields(file, &at) orelse return null;
        const machine = family == family_wild or (family == family_local and std.mem.eql(u8, fields[0], host));
        const display = fields[1].len == 0 or isNumber(fields[1], number);
        if (machine and display and std.mem.eql(u8, fields[2], cookie_name)) return fields[3];
    }
    return null;
}

fn isNumber(text: []const u8, number: u32) bool {
    const value = std.fmt.parseInt(u32, text, 10) catch return false;
    return value == number;
}

/// The four counted strings of an entry: address, display number, name, data.
fn readFields(file: []const u8, at: *usize) ?[4][]const u8 {
    var fields: [4][]const u8 = undefined;
    for (&fields) |*field| {
        if (at.* + 2 > file.len) return null;
        const len = std.mem.readInt(u16, file[at.*..][0..2], .big);
        at.* += 2;
        if (at.* + len > file.len) return null;
        field.* = file[at.*..][0..len];
        at.* += len;
    }
    return fields;
}

/// The setup request: byte order, protocol 11.0, and the cookie when there is one.
pub fn request(out: *wire.Outbox, cookie: ?[]const u8) Allocator.Error!void {
    try out.bytes.appendSlice(out.gpa, &.{ byte_order, 0 });
    try out.card16(11);
    try out.card16(0);
    const name: []const u8 = if (cookie != null) cookie_name else "";
    const data = cookie orelse "";
    try out.card16(@intCast(name.len));
    try out.card16(@intCast(data.len));
    try out.card16(0);
    try out.data(name);
    try out.data(data);
}

/// What the client works with: the ids it makes, the screen's root window and the visual it draws in.
pub const Setup = struct {
    id_base: u32,
    id_mask: u32,
    /// The longest request, in 4-byte words.
    max_request: u32,
    root: u32,
    visual: u32,
    depth: u8,
    /// The screen's size in pixels and in millimetres.
    pixels: [2]u16,
    millimetres: [2]u16,
    /// The first and the last key code the server has.
    keycodes: [2]u8 = .{ 8, 255 },
};

/// Why the setup did not go through: refused, cut short, a visual the app does not draw in, or no screen.
pub const Error = error{ SetupFailed, SetupTruncated, UnsupportedVisual, NoScreen };

/// Byte offsets in the answer of a successful setup.
const vendor_len_at = 24;
const keycodes_at = 34;
const max_request_at = 26;
const screens_at = 28;
const formats_at = 29;
const image_order_at = 30;
/// Bytes of the answer before the name of the vendor, which the formats and the screens follow.
const fixed_part = 40;
/// Bytes of each format of images: its depth, its bits per pixel and what is not read.
const format_size = 8;

/// The answer to the setup: anything but success (failed, or authentication asked) is `SetupFailed`. The screen
/// used is `screen` (the first when it has fewer), and its root visual must be 32-bit TrueColor in this byte order.
pub fn parse(answer: []const u8, screen: u32) Error!Setup {
    if (answer[0] != 1) return error.SetupFailed;
    if (answer.len < fixed_part) return error.SetupTruncated;
    if (answer[image_order_at] != image_order) return error.UnsupportedVisual;
    const vendor = wire.read16(answer, vendor_len_at);
    const formats_end = fixed_part + vendor + wire.padding(vendor) + @as(usize, answer[formats_at]) * format_size;
    if (formats_end > answer.len) return error.SetupTruncated;
    const count = answer[screens_at];
    if (count == 0) return error.NoScreen;
    var at = formats_end;
    for (0..@min(screen, count - 1)) |_| at = try skipScreen(answer, at);
    var setup = try readScreen(answer, at);
    if (bitsPerPixel(answer[fixed_part + vendor + wire.padding(vendor) .. formats_end], setup.depth) != 32) return error.UnsupportedVisual;
    setup.id_base = wire.read32(answer, 12);
    setup.id_mask = wire.read32(answer, 16);
    setup.max_request = wire.read16(answer, max_request_at);
    setup.keycodes = .{ answer[keycodes_at], answer[keycodes_at + 1] };
    return setup;
}

/// The bits per pixel of images of `depth`, 0 when the server lists none.
fn bitsPerPixel(formats: []const u8, depth: u8) u8 {
    var at: usize = 0;
    while (at < formats.len) : (at += format_size) {
        if (formats[at] == depth) return formats[at + 1];
    }
    return 0;
}

/// Bytes of a screen before its depths.
const screen_size = 40;
/// Bytes of a depth before its visuals.
const depth_size = 8;
/// Bytes of a visual.
const visual_size = 24;

/// Where the next screen starts.
fn skipScreen(answer: []const u8, start: usize) Error!usize {
    if (start + screen_size > answer.len) return error.SetupTruncated;
    var at = start + screen_size;
    for (0..answer[start + 39]) |_| {
        if (at + depth_size > answer.len) return error.SetupTruncated;
        at += depth_size + @as(usize, wire.read16(answer, at + 2)) * visual_size;
    }
    return at;
}

/// The screen at `start`, with its root visual found among its depths.
fn readScreen(answer: []const u8, start: usize) Error!Setup {
    const end = try skipScreen(answer, start);
    if (end > answer.len) return error.SetupTruncated;
    const visual = wire.read32(answer, start + 32);
    const depth = answer[start + 38];
    const masks = findVisual(answer[start + screen_size .. end], visual) orelse return error.UnsupportedVisual;
    const true_color = 4;
    if (masks.class != true_color or masks.red != 0xff0000 or masks.green != 0xff00 or masks.blue != 0xff) return error.UnsupportedVisual;
    return .{
        .id_base = 0,
        .id_mask = 0,
        .max_request = 0,
        .root = wire.read32(answer, start),
        .visual = visual,
        .depth = depth,
        .pixels = .{ wire.read16(answer, start + 20), wire.read16(answer, start + 22) },
        .millimetres = .{ wire.read16(answer, start + 24), wire.read16(answer, start + 26) },
    };
}

/// A visual as the server lists it: its class (4 is TrueColor) and the mask of each color in a pixel.
const Visual = struct { class: u8, red: u32, green: u32, blue: u32 };

fn findVisual(depths: []const u8, id: u32) ?Visual {
    var at: usize = 0;
    while (at < depths.len) {
        const count = wire.read16(depths, at + 2);
        at += depth_size;
        for (0..count) |_| {
            const visual = depths[at..][0..visual_size];
            at += visual_size;
            if (wire.read32(visual, 0) != id) continue;
            return .{ .class = visual[4], .red = wire.read32(visual, 8), .green = wire.read32(visual, 12), .blue = wire.read32(visual, 16) };
        }
    }
    return null;
}

/// The ids the client makes: the base with the bits of the mask counted up.
pub const Ids = struct {
    base: u32,
    mask: u32,
    next: u32 = 1,

    pub fn make(self: *Ids) error{OutOfIds}!u32 {
        const step = self.mask & (~self.mask +% 1);
        const value = self.next * step;
        if (value & ~self.mask != 0 or value == 0) return error.OutOfIds;
        self.next += 1;
        return self.base | value;
    }
};
