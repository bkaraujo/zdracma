const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;
const layouts = @import("infrastructure/ui/toolkit/layout.zig");
const Box = layouts.Box;
const none = layouts.none;

const Tree = struct {
    nodes: std.ArrayList(layouts.Node) = .empty,

    fn deinit(self: *Tree) void {
        self.nodes.deinit(gpa);
    }

    fn add(self: *Tree, parent: u32, box: Box) !u32 {
        return layouts.add(&self.nodes, gpa, parent, box);
    }

    fn rect(self: *const Tree, index: u32) Rect {
        return self.nodes.items[index].rect;
    }

    fn arrange(self: *Tree, area: Rect) void {
        layouts.arrange(self.nodes.items, 0, area);
    }
};

fn r(x: i32, y: i32, w: i32, h: i32) Rect {
    return .{ .x = x, .y = y, .w = w, .h = h };
}

test "children are linked in the order they are added" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{});
    const a = try t.add(root, .{});
    const b = try t.add(root, .{});
    const c = try t.add(a, .{});
    try equal(@as(u32, 0), root);
    try equal(a, t.nodes.items[root].first);
    try equal(b, t.nodes.items[root].last);
    try equal(b, t.nodes.items[a].next);
    try equal(c, t.nodes.items[a].first);
    try equal(a, t.nodes.items[c].parent);
}

test "a column puts its children one under the other, with the gap and inside the padding" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .padding = .all(10), .gap = 4 });
    const a = try t.add(root, .{ .content = .{ 50, 20 } });
    const b = try t.add(root, .{ .content = .{ 30, 10 }, .padding = .symmetric(2, 1) });
    t.arrange(r(100, 200, 300, 300));
    try equal(r(100, 200, 300, 300), t.rect(root));
    try equal(r(110, 210, 50, 20), t.rect(a));
    try equal(r(110, 234, 34, 12), t.rect(b));
    try equal([2]i32{ 70, 56 }, t.nodes.items[root].need);
}

test "a row shares the room left by weight; the last that grows takes what rounding leaves" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .axis = .row, .gap = 10 });
    const fixed = try t.add(root, .{ .width = .{ .fixed = 40 }, .content = .{ 0, 10 } });
    const one = try t.add(root, .{ .width = .{ .grow = 1 }, .min = .{ 5, 0 } });
    const two = try t.add(root, .{ .width = .{ .grow = 2 } });
    t.arrange(r(0, 0, 151, 50));
    try equal(r(0, 0, 40, 10), t.rect(fixed));
    // 151 − 40 − 5 − 20 of gaps = 86 left: 28 to the first (with its 5), 58 to the second.
    try equal(r(50, 0, 33, 0), t.rect(one));
    try equal(r(93, 0, 58, 0), t.rect(two));
}

test "a child that grows stops at its max, and what it leaves goes to the others that grow" {
    var t: Tree = .{};
    defer t.deinit();
    const wide = std.math.maxInt(i32);
    const root = try t.add(none, .{ .axis = .row, .gap = 10 });
    const space = try t.add(root, .{ .width = .{ .grow = 1 } });
    const find = try t.add(root, .{ .width = .{ .grow = 1 }, .max = .{ 320, wide } });
    const small = try t.add(root, .{ .width = .{ .grow = 1 }, .max = .{ 40, wide } });
    const action = try t.add(root, .{ .width = .{ .fixed = 100 } });
    t.arrange(r(0, 0, 1130, 20));
    // 1130 − 100 − 30 of gaps = 1000 left: 40 and 320 to the ones that stop, the rest to the first.
    try equal(r(0, 0, 640, 0), t.rect(space));
    try equal(r(650, 0, 320, 0), t.rect(find));
    try equal(r(980, 0, 40, 0), t.rect(small));
    try equal(r(1030, 0, 100, 0), t.rect(action));
    // With room for none of the maxes but the smallest, the others share what is left.
    t.arrange(r(0, 0, 430, 20));
    try equal(r(0, 0, 130, 0), t.rect(space));
    try equal(r(140, 0, 130, 0), t.rect(find));
    try equal(r(280, 0, 40, 0), t.rect(small));
}

test "a child up to a size grows to it, and gives room up where there is little" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .axis = .row });
    const main = try t.add(root, .{ .width = .{ .grow = 64 } });
    const panel = try t.add(root, .{ .width = .{ .upto = .{ .most = 360, .weight = 36 } }, .height = .{ .upto = .{ .most = 50 } } });
    t.arrange(r(0, 0, 1100, 80));
    try equal(r(0, 0, 740, 0), t.rect(main));
    try equal(r(740, 0, 360, 50), t.rect(panel));
    t.arrange(r(0, 0, 500, 20));
    try equal(r(0, 0, 320, 0), t.rect(main));
    try equal(r(320, 0, 180, 20), t.rect(panel));
}

test "a weight of zero grows nothing" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .axis = .row });
    const zero = try t.add(root, .{ .width = .{ .grow = 0 } });
    const one = try t.add(root, .{ .width = .{ .grow = 1 } });
    t.arrange(r(0, 0, 100, 10));
    try equal(@as(i32, 0), t.rect(zero).w);
    try equal(@as(i32, 100), t.rect(one).w);
}

test "with room left and nothing that grows, the children are justified" {
    const cases = [_]struct { layouts.Justify, [2]i32 }{
        .{ .start, .{ 0, 10 } },
        .{ .center, .{ 35, 45 } },
        .{ .end, .{ 70, 80 } },
        .{ .between, .{ 0, 80 } },
    };
    for (cases) |case| {
        var t: Tree = .{};
        defer t.deinit();
        const root = try t.add(none, .{ .axis = .row, .justify = case[0] });
        const a = try t.add(root, .{ .content = .{ 10, 10 } });
        const b = try t.add(root, .{ .content = .{ 20, 10 } });
        t.arrange(r(0, 0, 100, 10));
        try equal(case[1][0], t.rect(a).x);
        try equal(case[1][1], t.rect(b).x);
    }
}

test "between with one child puts it at the start; what does not fit overflows" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .axis = .column, .justify = .between });
    const a = try t.add(root, .{ .content = .{ 10, 10 } });
    t.arrange(r(0, 0, 100, 100));
    try equal(r(0, 0, 10, 10), t.rect(a));
    var u: Tree = .{};
    defer u.deinit();
    const top = try u.add(none, .{ .justify = .end });
    const big = try u.add(top, .{ .content = .{ 10, 300 } });
    u.arrange(r(0, 0, 100, 100));
    try equal(r(0, 0, 10, 300), u.rect(big));
}

test "what shrinks gives way to its siblings, and scrolls no further than its last child" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .gap = 5 });
    const title = try t.add(root, .{ .content = .{ 10, 20 } });
    const body = try t.add(root, .{ .shrinks = true, .scroll = .{ 0, 500 } });
    const content = try t.add(body, .{ .content = .{ 10, 100 } });
    const foot = try t.add(root, .{ .content = .{ 10, 10 } });
    t.arrange(r(0, 0, 100, 80));
    try equal(r(0, 0, 10, 20), t.rect(title));
    try equal(r(0, 25, 10, 40), t.rect(body));
    try equal(r(0, -35, 10, 100), t.rect(content));
    try equal(r(0, 70, 10, 10), t.rect(foot));
    // With room it is as tall as its content, which does not scroll.
    t.arrange(r(0, 0, 100, 200));
    try equal(r(0, 25, 10, 100), t.rect(body));
    try equal(r(0, 25, 10, 100), t.rect(content));
}

test "across the axis children are aligned, stretched, or filled when they grow; a fixed size stays" {
    const cases = [_]struct { layouts.Align, Rect }{
        .{ .start, r(0, 0, 10, 10) },
        .{ .center, r(0, 45, 10, 10) },
        .{ .end, r(0, 90, 10, 10) },
        .{ .stretch, r(0, 0, 10, 60) },
    };
    for (cases) |case| {
        var t: Tree = .{};
        defer t.deinit();
        const root = try t.add(none, .{ .axis = .row, .cross = case[0] });
        const a = try t.add(root, .{ .content = .{ 10, 10 }, .max = .{ 1000, 60 } });
        const fixed = try t.add(root, .{ .width = .{ .fixed = 5 }, .height = .{ .fixed = 20 } });
        const grows = try t.add(root, .{ .height = .{ .grow = 1 }, .content = .{ 1, 1 } });
        t.arrange(r(0, 0, 100, 100));
        try equal(case[1], t.rect(a));
        try equal(@as(i32, 20), t.rect(fixed).h);
        try equal(r(15, 0, 1, 100), t.rect(grows));
    }
}

test "a size is kept between its bounds; a maximum under the minimum gives the minimum" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{});
    const small = try t.add(root, .{ .content = .{ 5, 5 }, .min = .{ 20, 30 } });
    const big = try t.add(root, .{ .width = .{ .fixed = 500 }, .content = .{ 0, 50 }, .max = .{ 100, 40 } });
    const odd = try t.add(root, .{ .content = .{ 50, 50 }, .min = .{ 30, 0 }, .max = .{ 10, 1000 } });
    t.arrange(r(0, 0, 1000, 1000));
    try equal(r(0, 0, 20, 30), t.rect(small));
    try equal(r(0, 30, 100, 40), t.rect(big));
    try equal(r(0, 70, 30, 50), t.rect(odd));
}

test "the padding never leaves a negative inside" {
    var t: Tree = .{};
    defer t.deinit();
    const root = try t.add(none, .{ .padding = .all(30), .cross = .stretch });
    const a = try t.add(root, .{});
    t.arrange(r(0, 0, 40, 40));
    try equal(r(30, 30, 0, 0), t.rect(a));
}
