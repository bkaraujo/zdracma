const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const properties = @import("infrastructure/ui/platform/x11/properties.zig");
const setups = @import("infrastructure/ui/platform/x11/setup.zig");
const wire = @import("infrastructure/ui/platform/x11/wire.zig");
const xserver = @import("support/xserver.zig");

test "Wayland wins; X11 only with a DISPLAY and no WAYLAND_DISPLAY; with neither, Wayland's default" {
    const backends = @import("infrastructure/ui/platform/linux/backend.zig");
    try equal(backends.Backend.wayland, backends.pick("wayland-0", ":0"));
    try equal(backends.Backend.x11, backends.pick(null, ":0"));
    try equal(backends.Backend.x11, backends.pick("", ":1"));
    try equal(backends.Backend.wayland, backends.pick(null, null));
    try equal(backends.Backend.wayland, backends.pick(null, ""));
}

test "a request is padded to a word and says its length; each one counts" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try equal(@as(u16, 1), try out.begin(16, 0));
    try out.card16(4);
    try out.card16(0);
    try out.data("ATOM");
    try out.end(100);
    try equal(@as(u16, 2), try out.begin(8, 3));
    try out.card8(7);
    try out.end(100);
    try out.fd(42);
    try equal(@as(usize, 20), out.bytes.items.len);
    try equal(@as(u16, 3), xserver.get16(out.bytes.items, 2));
    try equalSlices(u8, &.{ 8, 3, 2, 0, 7, 0, 0, 0 }, out.bytes.items[12..20]);
    try equalSlices(i32, &.{42}, out.fds.items);
    out.clear();
    try equal(@as(usize, 0), out.bytes.items.len + out.fds.items.len);
}

test "a request longer than the server takes is not written and does not count" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    _ = try out.begin(1, 0);
    try out.end(10);
    _ = try out.begin(18, 0);
    try out.data(&@as([40]u8, @splat(1)));
    try equal(error.TooLong, out.end(10));
    try equal(@as(usize, 4), out.bytes.items.len);
    try equal(@as(u16, 2), try out.begin(1, 0));
    try out.data(&@as([0x40000]u8, @splat(1)));
    try equal(error.TooLong, out.end(std.math.maxInt(u32)));
}

test "the inbox cuts the setup's answer, events, errors and replies, waiting for what has not come" {
    var inbox: wire.Inbox = .{ .gpa = gpa };
    defer inbox.deinit();
    try inbox.feed(&.{ 1, 0, 11, 0 });
    try equal(@as(?[]const u8, null), inbox.next());
    var answer: [12]u8 = @splat(0);
    xserver.put16(&answer, 6, 1);
    try inbox.feed(answer[4..]);
    try equal(@as(usize, 12), inbox.next().?.len);
    try equal(@as(?[]const u8, null), inbox.next());
    var reply: [40]u8 = @splat(0);
    reply[0] = 1;
    xserver.put32(&reply, 4, 2);
    try inbox.feed(reply[0..36]);
    try equal(@as(?[]const u8, null), inbox.next());
    try inbox.feed(reply[36..]);
    try equal(@as(usize, 40), inbox.next().?.len);
    var generic: [36]u8 = @splat(0);
    generic[0] = 35;
    xserver.put32(&generic, 4, 1);
    const event = xserver.eventCode(12);
    try inbox.feed(&generic ++ event);
    try equal(@as(usize, 36), inbox.next().?.len);
    try equal(@as(usize, 32), inbox.next().?.len);
    try inbox.feed(event[0..10]);
    try equal(@as(?[]const u8, null), inbox.next());
}

test "DISPLAY of this machine: number and screen; another machine or nonsense is none" {
    try equal(@as(?setups.Address, .{ .number = 0 }), setups.parseDisplay(":0"));
    try equal(@as(?setups.Address, .{ .number = 1, .screen = 2 }), setups.parseDisplay(":1.2"));
    try equal(@as(?setups.Address, .{ .number = 3 }), setups.parseDisplay("unix:3"));
    try equal(@as(?setups.Address, .{ .number = 4 }), setups.parseDisplay("localhost:4.0"));
    try equal(@as(?setups.Address, null), setups.parseDisplay("server:0"));
    try equal(@as(?setups.Address, null), setups.parseDisplay("0"));
    try equal(@as(?setups.Address, null), setups.parseDisplay(":x"));
    try equal(@as(?setups.Address, null), setups.parseDisplay(":0.y"));
}

/// An entry of an `Xauthority` file.
fn entry(a: std.mem.Allocator, list: *std.ArrayList(u8), family: u16, fields: [4][]const u8) !void {
    var buffer: [2]u8 = undefined;
    std.mem.writeInt(u16, &buffer, family, .big);
    try list.appendSlice(a, &buffer);
    for (fields) |field| {
        std.mem.writeInt(u16, &buffer, @intCast(field.len), .big);
        try list.appendSlice(a, &buffer);
        try list.appendSlice(a, field);
    }
}

test "the cookie of the display, on this machine or any; other displays, machines and kinds are skipped" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    var file: std.ArrayList(u8) = .empty;
    try entry(a, &file, 256, .{ "other", "0", setups.cookie_name, "no" });
    try entry(a, &file, 256, .{ "host", "x", setups.cookie_name, "nonsense" });
    try entry(a, &file, 256, .{ "host", "1", setups.cookie_name, "one" });
    try entry(a, &file, 256, .{ "host", "0", "XDM-AUTHORIZATION-1", "xdm" });
    try entry(a, &file, 0, .{ "host", "0", setups.cookie_name, "tcp" });
    try entry(a, &file, 256, .{ "host", "0", setups.cookie_name, "zero" });
    try equalStrings("zero", setups.findCookie(file.items, "host", 0).?);
    try equalStrings("one", setups.findCookie(file.items, "host", 1).?);
    try equal(@as(?[]const u8, null), setups.findCookie(file.items, "host", 7));
    var wild: std.ArrayList(u8) = .empty;
    try entry(a, &wild, 65535, .{ "", "", setups.cookie_name, "any" });
    try equalStrings("any", setups.findCookie(wild.items, "elsewhere", 9).?);
    try equal(@as(?[]const u8, null), setups.findCookie(file.items[0..5], "host", 0));
    try equal(@as(?[]const u8, null), setups.findCookie(file.items[0..8], "host", 0));
    try equal(@as(?[]const u8, null), setups.findCookie(&.{ 1, 0, 0 }, "host", 0));
}

test "the setup request says this byte order and 11.0, with the cookie or without" {
    var out: wire.Outbox = .{ .gpa = gpa };
    defer out.deinit();
    try setups.request(&out, null);
    try equal(@as(usize, 12), out.bytes.items.len);
    try equal(@as(u16, 11), xserver.get16(out.bytes.items, 2));
    out.clear();
    try setups.request(&out, "abcdefghijklmnop");
    try equal(@as(usize, 12 + 20 + 16), out.bytes.items.len);
    try equal(@as(u16, 18), xserver.get16(out.bytes.items, 6));
    try equalStrings(setups.cookie_name, out.bytes.items[12..30]);
}

test "the answer to the setup gives the ids, the longest request and the chosen screen" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const answer = try xserver.setupAnswer(arena.allocator(), .{ .count = 2, .max_request = 4096 });
    const first = try setups.parse(answer, 0);
    try equal(@as(u32, xserver.id_base), first.id_base);
    try equal(@as(u32, xserver.id_mask), first.id_mask);
    try equal(@as(u32, 4096), first.max_request);
    try equal(@as(u32, xserver.root), first.root);
    try equal(@as(u32, xserver.visual), first.visual);
    try equal(@as(u8, 24), first.depth);
    try equal([2]u16{ 1920, 1080 }, first.pixels);
    try equal([2]u16{ 508, 285 }, first.millimetres);
    try equal(@as(u32, xserver.root + 1), (try setups.parse(answer, 1)).root);
    try equal(@as(u32, xserver.root + 1), (try setups.parse(answer, 9)).root);
}

test "a setup refused, cut short, with no screen or with a visual it cannot draw in is an error" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try equal(error.SetupFailed, setups.parse(try xserver.setupAnswer(a, .{ .status = 0 }), 0));
    const good = try xserver.setupAnswer(a, .{ .count = 2 });
    try equal(error.SetupTruncated, setups.parse(good[0..30], 0));
    try equal(error.SetupTruncated, setups.parse(good[0..50], 0));
    try equal(error.SetupTruncated, setups.parse(good[0..90], 1));
    try equal(error.SetupTruncated, setups.parse(good[0..100], 0));
    try equal(error.SetupTruncated, setups.parse(good[0..130], 1));
    try equal(error.SetupTruncated, setups.parse(good[0..125], 0));
    try equal(error.NoScreen, setups.parse(try xserver.setupAnswer(a, .{ .count = 0 }), 0));
    try equal(error.UnsupportedVisual, setups.parse(try xserver.setupAnswer(a, .{ .order = 9 }), 0));
    try equal(error.UnsupportedVisual, setups.parse(try xserver.setupAnswer(a, .{ .class = 3 }), 0));
    try equal(error.UnsupportedVisual, setups.parse(try xserver.setupAnswer(a, .{ .red = 0xf800 }), 0));
    try equal(error.UnsupportedVisual, setups.parse(try xserver.setupAnswer(a, .{ .bits_per_pixel = 24 }), 0));
    try equal(error.UnsupportedVisual, setups.parse(try xserver.setupAnswer(a, .{ .format_depth = 32 }), 0));
    const other = try a.dupe(u8, good);
    xserver.put32(other, 60 + 48, 0x99);
    try equal(error.UnsupportedVisual, setups.parse(other, 0));
}

test "ids count up in the bits of the mask, until it has no more" {
    var ids: setups.Ids = .{ .base = 0x400000, .mask = 0x3 };
    try equal(@as(u32, 0x400001), try ids.make());
    try equal(@as(u32, 0x400002), try ids.make());
    try equal(@as(u32, 0x400003), try ids.make());
    try equal(error.OutOfIds, ids.make());
    var shifted: setups.Ids = .{ .base = 0, .mask = 0xf0 };
    try equal(@as(u32, 0x10), try shifted.make());
    var none: setups.Ids = .{ .base = 0, .mask = 0 };
    try equal(error.OutOfIds, none.make());
}

test "the scale comes from Xft.dpi, 96 being 100%; anything else is 100%" {
    try equal(@as(u16, 120), properties.scale("Xft.dpi:\t96\n"));
    try equal(@as(u16, 180), properties.scale("Xft.antialias:\t1\nXcursor.size: 24\n Xft.dpi : 144\r\n"));
    try equal(@as(u16, 120), properties.scale("Xft.antialias: 1\nno colon\n"));
    try equal(@as(u16, 120), properties.scale("Xft.dpi: lots"));
    try equal(@as(u16, 120), properties.scale("Xft.dpi: 4"));
    try equal(@as(u16, 120), properties.scale("Xft.dpi: 4000"));
}

test "the names of the layout, the missing ones empty" {
    const names = properties.rulesNames("evdev\x00pc105\x00br\x00abnt2\x00\x00");
    try equalStrings("evdev", names[0]);
    try equalStrings("br", names[2]);
    try equalStrings("abnt2", names[3]);
    try equalStrings("", names[4]);
    const short = properties.rulesNames("evdev\x00pc105");
    try equalStrings("pc105", short[1]);
    try equalStrings("", short[2]);
    try expect(properties.rulesNames("")[0].len == 0);
}
