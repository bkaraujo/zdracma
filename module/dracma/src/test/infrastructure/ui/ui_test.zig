const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const fonts = @import("infrastructure/ui/gfx/font/font.zig");
const inputs = @import("infrastructure/ui/toolkit/input.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

const red: commands.Color = .{ .r = 255, .g = 0, .b = 0, .a = 255 };
const style: uis.Style = .{ .font = @enumFromInt(0), .size = 16 * 64, .scale = 120 };

const Fixture = struct {
    font_list: [1]fonts.Font,
    ui: Ui,
    arena: std.heap.ArenaAllocator,
    list: commands.List = .empty,

    fn init(self: *Fixture) !void {
        const embedded = @import("infrastructure/ui/gfx/font/embedded.zig");
        self.font_list = .{try .parse(embedded.regular)};
        self.ui = .init(gpa, &self.font_list);
        self.arena = .init(gpa);
    }

    fn deinit(self: *Fixture) void {
        self.ui.deinit();
        self.arena.deinit();
    }

    fn begin(self: *Fixture) !void {
        _ = self.arena.reset(.retain_capacity);
        self.list = .empty;
        try self.ui.begin(self.arena.allocator(), .{ .x = 0, .y = 0, .w = 200, .h = 100 }, 120);
    }

    fn end(self: *Fixture) ![]const commands.Command {
        try self.ui.end(&self.list);
        return self.list.finish();
    }

    /// A row with two buttons of 50 × 20, A focusable and B not, and C focusable; their interactions.
    fn buttons(self: *Fixture) ![3]uis.Interaction {
        try self.begin();
        _ = try self.ui.open(.{ .name = "row" }, .{ .axis = .row });
        var result: [3]uis.Interaction = undefined;
        for ([_][]const u8{ "a", "b", "c" }, 0..) |name, index| {
            _ = try self.ui.leaf(.{ .name = name }, .{ .width = .{ .fixed = 50 }, .height = .{ .fixed = 20 } });
            result[index] = try self.ui.interact(.{ .focusable = index != 1 });
        }
        try self.ui.close();
        _ = try self.end();
        return result;
    }

    fn feed(self: *Fixture, events: []const inputs.Event) !void {
        for (events) |event| try self.ui.feed(event);
    }
};

fn id(path: []const []const u8) uis.Id {
    var result: uis.Id = .root;
    for (path) |name| result = result.child(name);
    return result;
}

test "a frame paints its parts in the order of the tree, children inside their clip" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.begin();
    const panel = try f.ui.open(.{ .name = "panel" }, .{ .padding = .all(5), .width = .{ .grow = 1 } });
    try f.ui.paint(.{ .fill = .{ .color = red, .radius = 3 } });
    f.ui.clip();
    _ = try f.ui.leaf(.{ .index = 2 }, .{ .content = .{ 10, 10 } });
    try f.ui.paint(.{ .border = .{ .color = red } });
    try f.ui.close();
    const word = try f.ui.leaf(.{ .name = "word" }, .{ .width = .{ .fixed = 100 }, .height = .{ .fixed = 40 } });
    try f.ui.paint(.{ .text = .{ .text = "Oi", .style = style, .color = red, .alignment = .center } });
    try f.ui.paint(.{ .text = .{ .text = "top", .style = style, .color = red, .middle = false, .wrap = true } });
    const list = try f.end();
    try equal(id(&.{"panel"}), panel);
    try equal(id(&.{"word"}), word);
    try equal(std.meta.Tag(commands.Command).fill, std.meta.activeTag(list[0]));
    try equal(Rect{ .x = 0, .y = 0, .w = 200, .h = 20 }, list[0].fill.rect);
    try equal(Rect{ .x = 0, .y = 0, .w = 200, .h = 20 }, list[1].push_clip);
    try equal(Rect{ .x = 5, .y = 5, .w = 10, .h = 10 }, list[2].border.rect);
    try equal(std.meta.Tag(commands.Command).pop_clip, std.meta.activeTag(list[3]));
    try equal(@as(usize, 4 + 2 + 3), list.len);
    try expect(list[4].glyph.origin[0] >= 35 and list[4].glyph.origin[1] > 20 + 10);
    try expect(list[6].glyph.origin[1] < 20 + 20);
    try equal(Rect{ .x = 0, .y = 20, .w = 100, .h = 40 }, f.ui.rectOf(word).?);
    try equal(@as(?Rect, null), f.ui.rectOf(id(&.{"nothing"})));
}

test "a clip with no children is not written" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.begin();
    _ = try f.ui.leaf(.{ .name = "a" }, .{ .content = .{ 10, 10 } });
    f.ui.clip();
    try f.ui.paint(.{ .fill = .{ .color = red } });
    try equal(@as(usize, 1), (try f.end()).len);
}

test "a part named twice, a close too many, a frame left open and an unknown font are errors" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.begin();
    _ = try f.ui.leaf(.{ .name = "a" }, .{});
    try equal(error.DuplicateId, f.ui.leaf(.{ .name = "a" }, .{}));
    try equal(error.NotOpen, f.ui.close());
    _ = try f.ui.open(.{ .name = "b" }, .{});
    try equal(error.StillOpen, f.ui.end(&f.list));
    try f.ui.close();
    try f.ui.paint(.{ .text = .{ .text = "x", .style = .{ .font = @enumFromInt(3), .size = 64, .scale = 120 }, .color = red } });
    try equal(error.UnknownFont, f.ui.end(&f.list));
    try equal(error.UnknownFont, f.ui.measure("x", .{ .font = @enumFromInt(1), .size = 64, .scale = 120 }));
}

test "logical pixels follow the scale; text is measured on one line" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    try f.ui.begin(f.arena.allocator(), .{ .x = 0, .y = 0, .w = 10, .h = 10 }, 180);
    try equal(@as(i32, 15), f.ui.px(10));
    const one = try f.ui.measure("Oi", style);
    const two = try f.ui.measure("Oi Oi", style);
    try expect(two[0] > 2 * one[0]);
    try equal(one[1], two[1]);
}

test "the pointer is tested against the frame before: a click is a press and a release over the same part" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    var got = try f.buttons();
    try expect(!got[0].hovered);
    try f.feed(&.{.{ .pointer = .{ 10, 10 } }});
    got = try f.buttons();
    try expect(got[0].hovered and !got[0].pressed and !got[1].hovered);
    try f.feed(&.{.{ .button = .{ .pressed = true, .at = .{ 10, 10 } } }});
    got = try f.buttons();
    try expect(got[0].pressed and got[0].held and got[0].focused and !got[0].clicked);
    got = try f.buttons();
    try expect(got[0].held and !got[0].pressed);
    try f.feed(&.{.{ .button = .{ .pressed = false, .at = .{ 12, 10 } } }});
    got = try f.buttons();
    try expect(got[0].clicked and !got[0].held and got[0].focused);
    got = try f.buttons();
    try expect(!got[0].clicked and got[0].focused);
}

test "a release away from the part is no click; a press on what takes no focus drops it" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    _ = try f.buttons();
    try f.feed(&.{ .{ .button = .{ .pressed = true, .at = .{ 10, 10 } } }, .{ .pointer = .{ 60, 10 } } });
    _ = try f.buttons();
    try f.feed(&.{.{ .button = .{ .pressed = false, .at = .{ 60, 10 } } }});
    var got = try f.buttons();
    try expect(!got[0].clicked and !got[1].clicked and got[1].hovered and got[0].focused);
    try f.feed(&.{ .{ .button = .{ .pressed = true, .at = .{ 60, 10 } } }, .{ .button = .{ .pressed = false, .at = .{ 60, 10 } } } });
    got = try f.buttons();
    try expect(got[1].clicked and !got[1].focused and !got[0].focused);
    try f.feed(&.{ .leave, .{ .button = .{ .pressed = true, .at = .{ 500, 500 } } } });
    got = try f.buttons();
    try expect(!got[0].hovered and !got[1].hovered and !got[2].hovered);
    try f.feed(&.{.leave});
    try f.feed(&.{.{ .button = .{ .pressed = true, .at = .{ 110, 10 } } }});
    _ = try f.buttons();
    try f.feed(&.{.leave});
    got = try f.buttons();
    try expect(got[2].focused and got[2].held);
}

test "Tab and Shift+Tab move the focus through the parts that take it, round" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    const tab: inputs.Event = .{ .key = .{ .key = .tab } };
    const back: inputs.Event = .{ .key = .{ .key = .tab, .modifiers = .{ .shift = true } } };
    _ = try f.buttons();
    try f.feed(&.{tab});
    _ = try f.buttons();
    try equal(id(&.{ "row", "a" }), f.ui.focus);
    try f.feed(&.{tab});
    _ = try f.buttons();
    try equal(id(&.{ "row", "c" }), f.ui.focus);
    try f.feed(&.{tab});
    _ = try f.buttons();
    try equal(id(&.{ "row", "a" }), f.ui.focus);
    try f.feed(&.{back});
    _ = try f.buttons();
    try equal(id(&.{ "row", "c" }), f.ui.focus);
    try f.feed(&.{ tab, back });
    _ = try f.buttons();
    try equal(id(&.{ "row", "c" }), f.ui.focus);
    f.ui.focus = uis.nobody;
    try f.feed(&.{back});
    _ = try f.buttons();
    try equal(id(&.{ "row", "c" }), f.ui.focus);
}

test "a focus whose part is gone is dropped; with nothing to focus Tab does nothing" {
    var f: Fixture = undefined;
    try f.init();
    defer f.deinit();
    _ = try f.buttons();
    try f.feed(&.{.{ .key = .{ .key = .tab } }});
    _ = try f.buttons();
    try f.begin();
    try f.feed(&.{.{ .key = .{ .key = .tab } }});
    _ = try f.end();
    try equal(uis.nobody, f.ui.focus);
}

test "the input of a frame: keys taken once, text and paste gathered, scroll summed; the next frame starts clean" {
    var frame: inputs.Frame = .{};
    defer frame.deinit(gpa);
    try frame.add(gpa, .{ .key = .{ .key = .character, .codepoint = 'c', .modifiers = .{ .control = true } } });
    try frame.add(gpa, .{ .key = .{ .key = .enter } });
    try frame.add(gpa, .{ .text = "ol" });
    try frame.add(gpa, .{ .text = "á" });
    try frame.add(gpa, .{ .paste = "um" });
    try frame.add(gpa, .{ .paste = "dois" });
    try frame.add(gpa, .{ .scroll = .{ 1, 2 } });
    try frame.add(gpa, .{ .scroll = .{ 3, -4 } });
    try frame.add(gpa, .{ .focus = false });
    try frame.add(gpa, .{ .button = .{ .pressed = true, .at = .{ 1, 1 } } });
    try frame.add(gpa, .{ .button = .{ .pressed = false, .at = .{ 2, 2 } } });
    try frame.add(gpa, .{ .button = .{ .pressed = true, .at = .{ 3, 3 } } });
    try equal(@as(?[2]i32, .{ 1, 1 }), frame.press_at);
    try equal(@as(?[2]i32, .{ 3, 3 }), frame.pointer);
    try expect(!frame.take(.enter, .{ .shift = true }));
    try expect(frame.take(.enter, .{}));
    try expect(!frame.take(.enter, .{}));
    try std.testing.expectEqualStrings("olá", frame.text.items);
    try std.testing.expectEqualStrings("dois", frame.paste.items);
    try expect(frame.pasted and !frame.focused);
    try equal([2]i32{ 4, -2 }, frame.scroll);
    frame.next();
    try equal(@as(usize, 0), frame.keys.items.len + frame.text.items.len);
    try expect(!frame.pasted);
    try equal([2]i32{ 0, 0 }, frame.scroll);
}

test "a frame where the user acted: a press, a release, the wheel, a key, text or a paste; a move of the pointer is not" {
    const acts = [_]inputs.Event{
        .{ .button = .{ .pressed = true, .at = .{ 1, 1 } } },
        .{ .button = .{ .pressed = false, .at = .{ 1, 1 } } },
        .{ .scroll = .{ 1, 0 } },
        .{ .scroll = .{ 0, 1 } },
        .{ .key = .{ .key = .tab } },
        .{ .text = "a" },
        .{ .paste = "b" },
    };
    for (acts) |act| {
        var frame: inputs.Frame = .{};
        defer frame.deinit(gpa);
        try frame.add(gpa, act);
        try expect(frame.acted());
    }
    var frame: inputs.Frame = .{};
    defer frame.deinit(gpa);
    try frame.add(gpa, .{ .pointer = .{ 3, 3 } });
    try frame.add(gpa, .{ .focus = false });
    try expect(!frame.acted());
}

/// What each pass takes of `events`, a letter for each: p the pointer, d and u the button, k a key, t text, v a paste.
fn passesOf(events: []const inputs.Event, out: []u8) ![]const u8 {
    var queue: inputs.Queue = .{};
    defer queue.deinit(gpa);
    for (events) |event| try queue.push(gpa, event);
    var writer: std.Io.Writer = .fixed(out);
    var frame: inputs.Frame = .{};
    defer frame.deinit(gpa);
    while (true) {
        try queue.take(gpa, &frame);
        if (frame.pointer != null and !frame.pressed and !frame.released) try writer.writeAll("p");
        if (frame.pressed) try writer.writeAll("d");
        if (frame.released) try writer.writeAll("u");
        for (frame.keys.items) |_| try writer.writeAll("k");
        try writer.writeAll(frame.text.items);
        if (frame.pasted) try writer.print("<{s}>", .{frame.paste.items});
        frame.next();
        frame.pointer = null;
        if (queue.empty()) return writer.buffered();
        try writer.writeAll("|");
    }
}

test "each pass takes what is typed, one key or one click, in the order they came" {
    const strings = std.testing.expectEqualStrings;
    const down: inputs.Event = .{ .button = .{ .pressed = true, .at = .{ 1, 1 } } };
    const up: inputs.Event = .{ .button = .{ .pressed = false, .at = .{ 1, 1 } } };
    const move: inputs.Event = .{ .pointer = .{ 5, 5 } };
    const enter: inputs.Event = .{ .key = .{ .key = .enter } };
    const space: inputs.Event = .{ .key = .{ .key = .space } };
    const letter: inputs.Event = .{ .key = .{ .key = .character, .codepoint = 'a' } };
    const copy: inputs.Event = .{ .key = .{ .key = .character, .codepoint = 'c', .modifiers = .{ .control = true } } };
    const alt: inputs.Event = .{ .key = .{ .key = .character, .codepoint = 'c', .modifiers = .{ .alt = true } } };
    var out: [64]u8 = undefined;
    try strings("", try passesOf(&.{}, &out));
    try strings("250|k|300|k", try passesOf(&.{ .{ .text = "250" }, enter, .{ .text = "3" }, .{ .text = "00" }, enter }, &out));
    try strings("kkaa|k|k", try passesOf(&.{ letter, .{ .text = "a" }, letter, .{ .text = "a" }, copy, alt }, &out));
    // The space goes with what it types; another text after it does not.
    try strings("a|k |b|k|c", try passesOf(&.{ .{ .text = "a" }, space, .{ .text = " " }, .{ .text = "b" }, space, .{ .text = "c" } }, &out));
    try strings("du|du", try passesOf(&.{ down, move, up, move, down, up }, &out));
    try strings("a|d|b|d|k|d|<c>|<e>|f", try passesOf(&.{
        .{ .text = "a" },     down,                 .{ .text = "b" },
        down,                 enter,                down,
        .{ .paste = "c" },    .{ .paste = "e" },    .{ .text = "f" },
    }, &out));
}
