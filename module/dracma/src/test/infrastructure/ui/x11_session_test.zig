const std = @import("std");
const equal = std.testing.expectEqual;
const equalSlices = std.testing.expectEqualSlices;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const events = @import("infrastructure/ui/platform/event.zig");
const images = @import("infrastructure/ui/platform/x11/image.zig");
const protocol = @import("infrastructure/ui/platform/x11/protocol.zig");
const sessions = @import("infrastructure/ui/platform/x11/session.zig");
const xserver = @import("support/xserver.zig");
const Fixture = xserver.Fixture;
const get32 = xserver.get32;
const op = xserver.op;
const put16 = xserver.put16;
const put32 = xserver.put32;

test "the setup, the atoms, MIT-SHM, RandR and the resources come first; then the window is made, named and shown" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.session.start();
    try equal(@as(usize, 12), f.session.out.bytes.items.len);
    f.clear();
    try f.setUp();
    const asked = try f.opcodes();
    try equal(@as(usize, 14), asked.len);
    for (asked[0..11]) |code| try equal(op(.intern_atom), code);
    try equalSlices(u8, &.{ op(.query_extension), op(.query_extension), op(.get_property) }, asked[11..]);
    try f.answer();
    try equalSlices(u8, &.{
        xserver.shm_major, op(.open_font),       op(.create_glyph_cursor), op(.create_window), op(.create_gc),
        op(.change_property), op(.change_property), op(.change_property),     op(.change_property), op(.change_property),
        op(.map_window),      op(.get_keyboard_mapping), op(.get_modifier_mapping),
    }, try f.opcodes());
    try equal(@as(?events.Event, .{ .configure = .{ .width = 960, .height = 540, .scale = 120, .client_decoration = false } }), f.session.pop());
    try equal(@as(u32, 1), f.keys.calls);
    try equal(@as(u8, 9), f.keys.first);
    try equal(@as(u8, 2), f.keys.per);
    try equalSlices(u32, &.{ 0xff1b, 0, 'a', 'A' }, f.keys.keysyms[0..f.keys.count]);
    try equal(@as(u8, 2), f.keys.per_modifier);
    try equal(@as(u8, 66), f.keys.modifiers_given[2]);
    try expect(f.session.input.loaded);
    try expect(f.session.image.shm.usable);
    try equal(@as(u32, xserver.atomOf(.clipboard)), f.session.atom(.clipboard));
    try equal([2]u32{ 960, 540 }, f.session.size());
}

test "the window's requests: its place, size, events and cursor, its title, class, hints and closing by the window manager" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.session.start();
    f.clear();
    try f.setUp();
    _ = try f.requests();
    while (f.session.pending.items.len > 1) {
        const first = f.session.pending.items[0];
        var fields: [24]u8 = @splat(0);
        if (first.kind == .atom) put32(&fields, 0, xserver.atomOf(first.kind.atom));
        try f.feed(try xserver.reply(f.arena.allocator(), first.sequence, 0, &fields, ""));
    }
    try f.answer();
    const sent = try f.requests();
    const window = sent[2].bytes;
    try equal(@as(u32, f.session.window), get32(window, 4));
    try equal(@as(u32, xserver.root), get32(window, 8));
    try equalSlices(u16, &.{ 480, 270, 960, 540 }, &.{ xserver.get16(window, 12), xserver.get16(window, 14), xserver.get16(window, 16), xserver.get16(window, 18) });
    try equal(@as(u32, protocol.cw_bit_gravity | protocol.cw_event_mask | protocol.cw_cursor), get32(window, 28));
    try equal(@as(u32, protocol.event_mask), get32(window, 36));
    try equalStrings("dracma", sent[4].bytes[24..30]);
    try equalStrings("dracma\x00app\x00", sent[6].bytes[24..35]);
    try equal(@as(u32, xserver.atomOf(.wm_delete_window)), get32(sent[7].bytes, 24));
    try equalSlices(u32, &.{ protocol.atom_wm_normal_hints, protocol.atom_wm_size_hints, 18 }, &.{ get32(sent[8].bytes, 8), get32(sent[8].bytes, 12), get32(sent[8].bytes, 20) });
    try equalSlices(u32, &.{ 0xf, 480, 270, 960, 540 }, &.{ get32(sent[8].bytes, 24), get32(sent[8].bytes, 28), get32(sent[8].bytes, 32), get32(sent[8].bytes, 36), get32(sent[8].bytes, 40) });
    try expect(!f.session.image.shm.usable);
}

test "the desktop's scale is told and leaves the window's size to the monitor; a cookie goes in the setup" {
    var f: Fixture = undefined;
    f.initWith(.{ .title = "dracma", .app_id = "app", .cookie = "0123456789abcdef" });
    defer f.deinit();
    f.answers.resources = "Xft.dpi: 144\n";
    try f.session.start();
    try equal(@as(usize, 48), f.session.out.bytes.items.len);
    f.clear();
    try f.setUp();
    try f.answer();
    try equal([2]u32{ 960, 540 }, f.session.size());
    try equal(@as(u16, 180), f.session.pop().?.configure.scale);
}

test "the window's icon goes with its size and its pixels; one too big for a request is left out" {
    const icon = [_]u32{ 10, 10 } ++ @as([100]u32, @splat(0x80445566));
    for ([_]u16{ 0xffff, 100 }, [_]usize{ 6, 5 }) |max_request, properties| {
        var f: Fixture = undefined;
        f.initWith(.{ .title = "a", .app_id = "b", .icon = &icon });
        defer f.deinit();
        f.answers.screens.max_request = max_request;
        try f.session.start();
        f.clear();
        try f.setUp();
        f.clear();
        try f.answer();
        var changed: usize = 0;
        var found = false;
        for (try f.requests()) |request| {
            if (request.opcode != op(.change_property)) continue;
            changed += 1;
            if (get32(request.bytes, 8) != xserver.atomOf(.net_wm_icon)) continue;
            found = true;
            try equalSlices(u32, &.{ protocol.atom_cardinal, icon.len }, &.{ get32(request.bytes, 12), get32(request.bytes, 20) });
            for (icon, 0..) |word, index| try equal(word, get32(request.bytes, 24 + index * 4));
        }
        try equal(properties, changed);
        try equal(properties == 6, found);
    }
}

test "the logo is the window's icon: 64 by 64, opaque in the middle" {
    const logo = @import("infrastructure/ui/gfx/images.zig");
    try equalSlices(u32, &.{ logo.side, logo.side }, logo.window_icon[0..2]);
    try equal(@as(u32, 0xff), logo.window_icon[2 + 32 * logo.side + 16] >> 24);
}

test "MIT-SHM is used only when the server has it in version 1.2 or later" {
    const cases = [_]struct { shm: bool, version: [2]u16, usable: bool }{
        .{ .shm = false, .version = .{ 1, 2 }, .usable = false },
        .{ .shm = true, .version = .{ 1, 1 }, .usable = false },
        .{ .shm = true, .version = .{ 2, 0 }, .usable = true },
    };
    for (cases) |case| {
        var f: Fixture = undefined;
        f.init();
        defer f.deinit();
        f.answers.shm = case.shm;
        f.answers.shm_version = case.version;
        try f.boot();
        try equal(case.usable, f.session.image.shm.usable);
        try equal(@as(u8, if (case.shm) xserver.shm_major else 0), f.session.image.shm.major);
    }
}

test "a setup refused ends the session; so does an error of a request the window needs" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.screens.status = 0;
    try f.session.start();
    try equal(error.SetupFailed, f.setUp());
    var g: Fixture = undefined;
    g.init();
    defer g.deinit();
    try g.boot();
    try equal(error.ProtocolError, g.feed(&xserver.failure(3, 17, op(.create_window))));
    try equal(@as(?[2]u8, .{ 3, op(.create_window) }), g.session.failure);
    var h: Fixture = undefined;
    h.init();
    defer h.deinit();
    try h.boot();
    var mapping = xserver.event(.mapping_notify);
    mapping[4] = protocol.mapping_keyboard;
    try h.feed(&mapping);
    try equal(error.ProtocolError, h.feed(&xserver.failure(2, h.session.pending.items[0].sequence, op(.get_property))));
}

test "errors of another client's selection or of writing to its window do not end the session" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    for ([_]protocol.Request{ .change_property, .send_event, .convert_selection }) |request| {
        try f.feed(&xserver.failure(3, 40, op(request)));
    }
    try equal(@as(?[2]u8, null), f.session.failure);
}

test "replies to nothing asked and events not handled are ignored; a key's layout is read again when it changes" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    _ = try f.drain();
    const fields: [24]u8 = @splat(0);
    try f.feed(try xserver.reply(f.arena.allocator(), 999, 0, &fields, "more"));
    var generic: [36]u8 = @splat(0);
    generic[0] = protocol.generic_event;
    put32(&generic, 4, 1);
    try f.feed(&generic);
    try f.feed(&xserver.eventCode(14));
    var pointer_mapping = xserver.event(.mapping_notify);
    pointer_mapping[4] = 2;
    try f.feed(&pointer_mapping);
    try equal(@as(usize, 0), (try f.requests()).len);
    var keyboard_mapping = xserver.event(.mapping_notify);
    keyboard_mapping[4] = protocol.mapping_keyboard;
    try f.feed(&keyboard_mapping);
    var modifier_mapping = xserver.event(.mapping_notify);
    modifier_mapping[4] = protocol.mapping_modifier;
    try f.feed(&modifier_mapping);
    const asked = try f.requests();
    try equal(@as(usize, 4), asked.len);
    try equal(op(.get_keyboard_mapping), asked[0].opcode);
    // From the first key code the server has (9) to the last (10).
    try equalSlices(u8, &.{ 9, 2 }, asked[0].bytes[4..6]);
    try equal(op(.get_modifier_mapping), asked[3].opcode);
    f.answers.keysyms = &.{ 0xff1b, 0, 'q', 'Q' };
    // A reply that is not the first one waited for: the modifiers of the first pair, with no key codes.
    try f.feed(try xserver.reply(f.arena.allocator(), f.session.pending.items[1].sequence, 2, &fields, &.{}));
    try f.answer();
    try equal(@as(u32, 3), f.keys.calls);
    try equal(@as(u32, 'q'), f.keys.keysyms[2]);
    try equal(@as(usize, 0), (try f.drain()).len);
}

test "without a layout the window is made all the same, with no keys" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.session.system.layout = null;
    try f.boot();
    try expect(f.session.window != 0);
    try expect(!f.session.input.loaded);
    var press = xserver.event(.key_press);
    press[1] = xserver.key.a;
    try f.feed(&press);
    try equal(@as(usize, 1), (try f.drain()).len);
}

test "the window manager's size is told once; its close is a close; other messages are not" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    _ = try f.drain();
    var configure = xserver.event(.configure_notify);
    put16(&configure, 20, 960);
    put16(&configure, 22, 540);
    try f.feed(&configure);
    try equal(@as(usize, 0), (try f.drain()).len);
    put16(&configure, 20, 800);
    try f.feed(&configure);
    try equal(@as(u32, 800), f.session.pop().?.configure.width);
    var message = xserver.event(.client_message);
    put32(&message, 8, xserver.atomOf(.wm_protocols));
    put32(&message, 12, 77);
    try f.feed(&message);
    put32(&message, 8, 78);
    try f.feed(&message);
    try equal(@as(usize, 0), (try f.drain()).len);
    put32(&message, 8, xserver.atomOf(.wm_protocols));
    put32(&message, 12, xserver.atomOf(.wm_delete_window));
    message[0] |= protocol.sent_bit;
    try f.feed(&message);
    try equal(@as(?events.Event, .close), f.session.pop());
}

/// The window's memory, handed to the server when MIT-SHM is there.
fn acquired(f: *Fixture) !images.Target {
    return (try images.acquire(&f.session)).?;
}

fn completion(f: *Fixture) !void {
    try f.feed(&xserver.eventCode(xserver.shm_event));
}

test "with MIT-SHM the memory is handed over once and frames only say what to copy, one at a time" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    _ = try f.drain();
    const target = try acquired(&f);
    try expect(target.fresh);
    try equal(@as(u32, 960), target.surface.width);
    const attach = try f.requests();
    try equal(@as(u8, protocol.shm_attach_fd), attach[0].detail);
    try images.put(&f.session, &.{ .{ .x = 0, .y = 0, .w = 10, .h = 10 }, .{ .x = 2000, .y = 0, .w = 5, .h = 5 } });
    const sent = try f.requests();
    try equal(@as(usize, 1), sent.len);
    try equal(@as(u8, protocol.shm_put_image), sent[0].detail);
    try equal(@as(?images.Target, null), try images.acquire(&f.session));
    try completion(&f);
    try equal(@as(?events.Event, .redraw), f.session.pop());
    try expect(!(try acquired(&f)).fresh);
    try completion(&f);
    try equal(@as(?events.Event, null), f.session.pop());
}

test "a new size makes new memory and lets the server's segment go" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    _ = try acquired(&f);
    f.clear();
    var configure = xserver.event(.configure_notify);
    put16(&configure, 20, 300);
    put16(&configure, 22, 200);
    try f.feed(&configure);
    const target = try acquired(&f);
    try equal(@as(u32, 300), target.surface.width);
    const sent = try f.requests();
    try equalSlices(u8, &.{ protocol.shm_detach, protocol.shm_attach_fd }, &.{ sent[0].detail, sent[1].detail });
    try equal(@as(u32, 1), f.memory.destroyed);
}

test "without MIT-SHM the pixels go in the requests, in strips as long as a request may be" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.shm = false;
    f.answers.screens.max_request = 64;
    try f.boot();
    _ = try acquired(&f);
    try equal(@as(usize, 1), f.files.closed.items.len);
    try images.put(&f.session, &.{.{ .x = -5, .y = 0, .w = 25, .h = 5 }});
    const sent = try f.requests();
    try equal(@as(usize, 3), sent.len);
    for (sent) |request| try equal(op(.put_image), request.opcode);
    try equal(@as(u16, 20), xserver.get16(sent[0].bytes, 12));
    try equal(@as(u16, 2), xserver.get16(sent[0].bytes, 14));
    try equal(@as(u16, 1), xserver.get16(sent[2].bytes, 14));
    try images.put(&f.session, &.{.{ .x = 0, .y = 0, .w = 900, .h = 2 }});
    const parts = try f.requests();
    try equal(@as(usize, 32), parts.len);
    try equal(@as(u16, 900 - 15 * 58), xserver.get16(parts[15].bytes, 12));
}

test "an error of MIT-SHM turns it off: what was drawn is sent again in the requests, once" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    f.answers.screens.max_request = 0xffff;
    try f.boot();
    _ = try acquired(&f);
    try images.put(&f.session, &.{.{ .x = 0, .y = 0, .w = 4, .h = 4 }});
    _ = try f.requests();
    try f.feed(&xserver.failure(10, 20, xserver.shm_major));
    try expect(!f.session.image.shm.usable);
    try equal(@as(u32, 0), f.session.image.in_flight);
    const sent = try f.requests();
    try expect(sent.len > 0);
    for (sent) |request| try equal(op(.put_image), request.opcode);
    try f.feed(&xserver.failure(10, 21, xserver.shm_major));
    try equal(@as(usize, 0), (try f.requests()).len);
    try expect(try images.acquire(&f.session) != null);
}

test "an error of MIT-SHM before anything was drawn only turns it off" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    try f.feed(&xserver.failure(10, 20, xserver.shm_major));
    try expect(!f.session.image.shm.usable);
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "what is shown again comes from the memory; before a frame of this size it is drawn" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    _ = try f.drain();
    var expose = xserver.event(.expose);
    put16(&expose, 12, 10);
    put16(&expose, 14, 10);
    try f.feed(&expose);
    try equal(@as(?events.Event, .redraw), f.session.pop());
    _ = try acquired(&f);
    try images.put(&f.session, &.{});
    _ = try f.requests();
    try f.feed(&expose);
    try equal(@as(u8, protocol.shm_put_image), (try f.requests())[0].detail);
    var configure = xserver.event(.configure_notify);
    put16(&configure, 20, 300);
    put16(&configure, 22, 200);
    try f.feed(&configure);
    _ = try f.drain();
    try f.feed(&expose);
    try equal(@as(?events.Event, .redraw), f.session.pop());
}

test "no memory, no frame" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();
    f.memory.fail = true;
    try equal(error.ShmFailed, images.acquire(&f.session));
}

fn panel(arena: std.mem.Allocator, area: commands.Rect) ![]const commands.Command {
    var list: commands.List = .empty;
    try list.fill(arena, .{ .rect = area, .color = .{ .r = 250, .g = 250, .b = 252, .a = 255 } });
    try list.fill(arena, .{ .rect = .{ .x = 10, .y = 10, .w = 60, .h = 30 }, .radius = 6, .color = .{ .r = 40, .g = 110, .b = 200, .a = 255 } });
    return list.finish();
}

test "the window draws the app's commands in all of it, and only what changed" {
    var f: Fixture = undefined;
    f.init();
    defer f.deinit();
    try f.boot();

    const windows = @import("infrastructure/ui/platform/x11/window.zig");
    var window: windows.Window = undefined;
    try window.init(gpa);
    defer window.deinit();
    const area = windows.Window.content(&f.session);
    try equal(commands.Rect{ .x = 0, .y = 0, .w = 960, .h = 540 }, area);
    const app = try panel(f.arena.allocator(), area);
    try window.present(&f.session, f.arena.allocator(), app);
    const sent = try f.requests();
    try equal(@as(u8, protocol.shm_put_image), sent[sent.len - 1].detail);
    try equal(@as(u32, 0xfffafafc), f.session.image.pixels[0]);
    try window.present(&f.session, f.arena.allocator(), app);
    try equal(@as(usize, 0), (try f.requests()).len);
    try completion(&f);
    try window.present(&f.session, f.arena.allocator(), app);
    try equal(@as(usize, 0), (try f.requests()).len);
}
