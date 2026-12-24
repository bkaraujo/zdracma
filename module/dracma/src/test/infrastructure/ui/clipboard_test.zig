const std = @import("std");
const equal = std.testing.expectEqual;
const equalStrings = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const protocol = @import("infrastructure/ui/platform/linux/protocol.zig");
const first = protocol.server_ids;
const wire = @import("infrastructure/ui/platform/linux/wire.zig");
const compositor = @import("support/compositor.zig");
const id = compositor.id;
const fixtures = @import("support/fixture.zig");
const Fixture = fixtures.Fixture;

const second = protocol.server_ids + 1;

fn ready(f: *Fixture) !void {
    try f.init();
    try fixtures.withPointer(f);
}

/// The compositor makes offer `offer` and describes it with `types`.
fn offered(f: *Fixture, offer: u32, types: []const []const u8) !void {
    try f.server.say(&f.session, id.data_device, 0, .{offer});
    for (types) |kind| try f.server.say(&f.session, offer, 0, .{kind});
}

fn selection(f: *Fixture, offer: u32) !void {
    try f.server.say(&f.session, id.data_device, 5, .{offer});
}

fn pasted(f: *Fixture) ![]const u8 {
    return f.session.pop().?.paste;
}

test "what the app copies is offered as text and becomes the selection, with the serial of the last input" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try fixtures.click(&f, 0x113, 0);
    try expect(try f.session.copy("olá"));
    const source = f.session.clipboard.source;
    try f.expectPairs(&.{
        .{ id.data_device_manager, 0 },
        .{ source, 0 },
        .{ source, 0 },
        .{ source, 0 },
        .{ id.data_device, 1 },
    });
    try f.server.say(&f.session, source, 1, .{ @as([]const u8, "UTF8_STRING"), wire.Fd{ .fd = 60 } });
    try equalStrings("olá", f.files.written.items);
    try equal(@as(i32, 60), f.files.written_to);
    try std.testing.expectEqualSlices(i32, &.{60}, f.files.closed.items);
    try f.session.paste();
    try equalStrings("olá", try pasted(&f));
    try f.server.say(&f.session, source, 0, .{@as([]const u8, "text/plain")});
    try f.server.say(&f.session, source, 2, .{});
    try f.expectPairs(&.{.{ source, 1 }});
    try equal(@as(u32, 0), f.session.clipboard.source);
}

test "a source that is no longer the app's writes nothing, and its end goes away quietly" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try expect(try f.session.copy("um"));
    const old = f.session.clipboard.source;
    try expect(try f.session.copy("dois"));
    const new = f.session.clipboard.source;
    _ = try f.requests();
    try f.server.say(&f.session, old, 1, .{ @as([]const u8, "text/plain"), wire.Fd{ .fd = 61 } });
    try equal(@as(usize, 0), f.files.written.items.len);
    try std.testing.expectEqualSlices(i32, &.{61}, f.files.closed.items);
    try f.server.say(&f.session, old, 2, .{});
    try f.expectPairs(&.{.{ old, 1 }});
    try equal(new, f.session.clipboard.source);
}

test "without a clipboard in the compositor nothing is copied" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try expect(!try f.session.copy("x"));
    try f.session.paste();
    try equalStrings("", try pasted(&f));
}

test "pasting another program's text asks for its best type through a pipe the driver reads" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{ "image/png", "text/plain", "UTF8_STRING" });
    try selection(&f, first);
    try f.session.paste();
    try equal(@as(?i32, 300), f.session.pasting());
    try std.testing.expectEqualSlices(i32, &.{301}, f.session.out.fds.items);
    const sent = try f.requests();
    try equal(@as(usize, 1), sent.len);
    try equal(first, sent[0].object);
    try equal(protocol.data_offer_receive, sent[0].opcode);
    var args: wire.Args = .{ .data = sent[0].body };
    try equalStrings("UTF8_STRING", try args.string());
    try f.session.paste();
    try equal(@as(usize, 0), (try f.requests()).len);
    try f.session.pasteData("bom ");
    try f.session.pasteData("dia");
    try equal(@as(?@import("infrastructure/ui/platform/event.zig").Event, null), f.session.pop());
    try f.session.pasteDone();
    try equalStrings("bom dia", try pasted(&f));
    try equal(@as(?i32, null), f.session.pasting());
    try std.testing.expectEqualSlices(i32, &.{300}, f.files.closed.items);
    try f.session.pasteDone();
    try equal(@as(?@import("infrastructure/ui/platform/event.zig").Event, null), f.session.pop());
}

test "a selection with no text, or none at all, pastes nothing; so does a pipe that cannot be made" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{"image/png"});
    try selection(&f, first);
    try f.session.paste();
    try equalStrings("", try pasted(&f));
    try selection(&f, 0);
    try f.expectPairs(&.{.{ first, 2 }});
    try f.session.paste();
    try equalStrings("", try pasted(&f));
    try offered(&f, second, &.{"text/plain"});
    try selection(&f, second);
    f.files.fail_pipe = true;
    try f.session.paste();
    try equalStrings("", try pasted(&f));
    try equal(@as(usize, 0), (try f.requests()).len);
}

test "a new offer lets go of the one not taken; the same selection told again keeps it" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{"text/plain"});
    try offered(&f, second, &.{"text/plain;charset=utf-8"});
    try f.expectPairs(&.{.{ first, 2 }});
    try selection(&f, second);
    try f.server.say(&f.session, second, 0, .{@as([]const u8, "text/plain")});
    try selection(&f, second);
    try equal(@as(usize, 0), (try f.requests()).len);
    try equal(@as(?usize, 0), f.session.clipboard.selection.kind);
    try selection(&f, first + 7);
    try f.expectPairs(&.{.{ second, 2 }});
    try equal(first + 7, f.session.clipboard.selection.id);
    try equal(@as(?usize, null), f.session.clipboard.selection.kind);
    try f.server.say(&f.session, second, 1, .{@as(u32, 1)});
}

test "an offer for dragging over the window is let go; other drag events change nothing" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    const surface: u32 = id.surface;
    try offered(&f, first, &.{"text/plain"});
    try f.server.say(&f.session, id.data_device, 1, .{ @as(u32, 9), surface, fixtures.fixed(1), fixtures.fixed(1), first });
    try f.expectPairs(&.{.{ first, 2 }});
    try equal(@as(u32, 0), f.session.clipboard.offer.id);
    try offered(&f, second, &.{});
    try f.server.say(&f.session, second, 1, .{@as(u32, 1)});
    try f.server.say(&f.session, id.data_device, 1, .{ @as(u32, 9), surface, fixtures.fixed(1), fixtures.fixed(1), first });
    try f.server.say(&f.session, id.data_device, 1, .{ @as(u32, 9), surface, fixtures.fixed(1), fixtures.fixed(1), @as(u32, 0) });
    try f.server.say(&f.session, id.data_device, 2, .{});
    try equal(@as(usize, 0), (try f.requests()).len);
    try equal(second, f.session.clipboard.offer.id);
}

test "the pipe of a paste still being read is closed with the session" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{"text/plain"});
    try selection(&f, first);
    try f.session.paste();
    f.session.deinit();
    try std.testing.expectEqualSlices(i32, &.{300}, f.files.closed.items);
    f.session = try .init(std.testing.allocator, f.memory.source(), @import("support/input.zig").system(&f.files, &f.layout), .{
        .title = "t",
        .app_id = "a",
    });
}

test "descriptors that came with no message to take them are closed with the session" {
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try f.server.say(&f.session, id.keyboard, 9, .{wire.Fd{ .fd = 70 }});
    f.session.deinit();
    try std.testing.expectEqualSlices(i32, &.{70}, f.files.closed.items);
    f.session = try .init(std.testing.allocator, f.memory.source(), @import("support/input.zig").system(&f.files, &f.layout), .{
        .title = "t",
        .app_id = "a",
    });
}

test "a paste nobody answers is given up, and the next one is asked" {
    const boards = @import("infrastructure/ui/platform/linux/clipboard.zig");
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{"text/plain"});
    try selection(&f, first);
    try equal(@as(?i64, null), f.session.deadline());
    try f.session.tick(500);
    try f.session.paste();
    try equal(@as(?i64, 500), f.session.deadline());
    try f.session.tick(1_000);
    try equal(@as(?i64, 1_000 + boards.patience_ms), f.session.deadline());
    try f.session.pasteData("meio ");
    try f.session.tick(2_000);
    try f.session.tick(1_000 + boards.patience_ms);
    try equal(@as(?i32, 300), f.session.pasting());
    try f.session.tick(2_000 + boards.patience_ms);
    try equal(@as(?i32, null), f.session.pasting());
    try equalStrings("", f.session.pop().?.paste);
    try f.session.paste();
    try equal(@as(?i32, 302), f.session.pasting());
    // The key held is due first.
    f.session.keyboard.repeating = .{ .sym = 'a' };
    f.session.keyboard.next = 5;
    try equal(@as(?i64, 5), f.session.deadline());
}

test "a text too long is pasted up to the most, with no half character" {
    const boards = @import("infrastructure/ui/platform/linux/clipboard.zig");
    var f: Fixture = undefined;
    try ready(&f);
    defer f.deinit();
    try offered(&f, first, &.{"text/plain"});
    try selection(&f, first);
    try f.session.paste();
    const gpa = std.testing.allocator;
    const long = try gpa.alloc(u8, boards.most + 1);
    defer gpa.free(long);
    for (long, 0..) |*byte, at| byte.* = if (at == 0) 'x' else "ã"[(at - 1) % 2];
    try f.session.pasteData(long[0..10]);
    try f.session.pasteData(long[10..]);
    try equal(@as(?i32, null), f.session.pasting());
    try equal(@as(usize, boards.most - 1), f.session.pop().?.paste.len);

    try equalStrings("a", boards.whole("a\xe2\x82"));
    try equalStrings("€", boards.whole("€"));
    try equalStrings("", boards.whole(""));
    try equalStrings("a\xff", boards.whole("a\xff"));
    try equalStrings("\x80\x80", boards.whole("\x80\x80"));
}
