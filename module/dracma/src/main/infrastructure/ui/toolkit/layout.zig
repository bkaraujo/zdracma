//! The layout of a tree of boxes in rows and columns, in physical pixels: each box measures what it needs (its
//! content, or its children with the gaps and its padding), then gets a rectangle from its parent. Along the parent's
//! axis a box is as big as it needs (`fit`), of a fixed size, or grows (`grow`) to share the room left by weight; across
//! it a box is aligned or stretched. Nothing shrinks below what it needs, but a box that says so (`shrinks`): what does not
//! fit overflows, and the parent may clip it.
const std = @import("std");

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Rect = commands.Rect;

/// The index of no node: the parent of a root, or the end of a list of children.
pub const none: u32 = std.math.maxInt(u32);

/// The way the children of a box follow one another: side by side, or one under the other.
pub const Axis = enum { row, column };

/// `grow`: the weight of the room left it takes along its parent's axis; across, any weight fills the parent.
/// `upto`: grows by its weight, but to `most` pixels: it gives room up where its parent is narrow.
pub const Size = union(enum) { fit, fixed: i32, grow: u16, upto: struct { most: i32, weight: u16 = 1 } };

/// Where the children go along the axis when they leave room (no child grows).
pub const Justify = enum { start, center, end, between };

/// Where a child goes across the axis; `stretch` fills it.
pub const Align = enum { start, center, end, stretch };

/// The room between a box and its content, on each side, in physical pixels.
pub const Insets = struct {
    left: i32 = 0,
    top: i32 = 0,
    right: i32 = 0,
    bottom: i32 = 0,

    pub fn all(n: i32) Insets {
        return .{ .left = n, .top = n, .right = n, .bottom = n };
    }

    pub fn symmetric(horizontal: i32, vertical: i32) Insets {
        return .{ .left = horizontal, .top = vertical, .right = horizontal, .bottom = vertical };
    }
};

/// How a box asks to be laid out.
pub const Box = struct {
    axis: Axis = .column,
    width: Size = .fit,
    height: Size = .fit,
    /// Bounds of the size, the padding included.
    min: [2]i32 = .{ 0, 0 },
    max: [2]i32 = .{ std.math.maxInt(i32), std.math.maxInt(i32) },
    padding: Insets = .{},
    gap: i32 = 0,
    justify: Justify = .start,
    /// How its children go across its axis.
    cross: Align = .start,
    /// What its own content needs (text, an image), inside the padding.
    content: [2]i32 = .{ 0, 0 },
    /// How far its children are moved up and left (the part scrolled out of sight).
    scroll: [2]i32 = .{ 0, 0 },
    /// Of a column: gives up height when it, with its siblings, does not fit in the parent, and its children scroll (`scroll`
    /// goes no further than the last of them).
    shrinks: bool = false,
    /// When it grows, it still needs what its children do, not only `min`.
    whole: bool = false,
    /// Out of its parent's flow: it covers the parent's whole rectangle (a dialog over the screen), and its parent
    /// neither makes room for it nor measures it.
    layer: bool = false,
};

// fields: 7
pub const Node = struct {
    box: Box,
    parent: u32 = none,
    first: u32 = none,
    last: u32 = none,
    next: u32 = none,
    /// What it needs, then where it is.
    need: [2]i32 = .{ 0, 0 },
    rect: Rect = .empty,
};

/// Adds `box` as the last child of `parent` (none: a root); its index.
pub fn add(nodes: *std.ArrayList(Node), gpa: std.mem.Allocator, parent: u32, box: Box) !u32 {
    const index: u32 = @intCast(nodes.items.len);
    try nodes.append(gpa, .{ .box = settled(box), .parent = parent });
    if (parent == none) return index;
    const owner = &nodes.items[parent];
    if (owner.last == none) owner.first = index else nodes.items[owner.last].next = index;
    owner.last = index;
    return index;
}

/// `box` with what grows up to a size said as the rest of the layout reads it: a weight and a `max`.
fn settled(box: Box) Box {
    var made = box;
    if (box.width == .upto) {
        made.max[0] = @min(box.max[0], box.width.upto.most);
        made.width = .{ .grow = box.width.upto.weight };
    }
    if (box.height == .upto) {
        made.max[1] = @min(box.max[1], box.height.upto.most);
        made.height = .{ .grow = box.height.upto.weight };
    }
    return made;
}

/// Lays out the tree under `root` in `area`.
pub fn arrange(nodes: []Node, root: u32, area: Rect) void {
    measure(nodes, root);
    place(nodes, root, area);
}

fn sizeOf(box: Box, dimension: usize) Size {
    return if (dimension == 0) box.width else box.height;
}

fn mainOf(axis: Axis) usize {
    return if (axis == .row) 0 else 1;
}

fn clampTo(box: Box, dimension: usize, value: i32) i32 {
    return std.math.clamp(value, box.min[dimension], @max(box.min[dimension], box.max[dimension]));
}

/// Children first: what each box needs.
fn measure(nodes: []Node, index: u32) void {
    var child = nodes[index].first;
    while (child != none) : (child = nodes[child].next) measure(nodes, child);
    const node = &nodes[index];
    const inner = childrenNeed(nodes, index);
    const padding = node.box.padding;
    const wanted = [2]i32{
        @max(inner[0], node.box.content[0]) +| padding.left +| padding.right,
        @max(inner[1], node.box.content[1]) +| padding.top +| padding.bottom,
    };
    for (0..2) |dimension| {
        const fixed = switch (sizeOf(node.box, dimension)) {
            .fixed => |value| value,
            .fit => wanted[dimension],
            .grow, .upto => if (node.box.whole) wanted[dimension] else node.box.min[dimension],
        };
        node.need[dimension] = clampTo(node.box, dimension, fixed);
    }
}

/// The children laid along the axis with their gaps, and the biggest across it.
fn childrenNeed(nodes: []const Node, index: u32) [2]i32 {
    const node = nodes[index];
    const main = mainOf(node.box.axis);
    var total = [2]i32{ 0, 0 };
    var count: i32 = 0;
    var child = node.first;
    while (child != none) : (child = nodes[child].next) {
        if (nodes[child].box.layer) continue;
        total[main] +|= nodes[child].need[main];
        total[1 - main] = @max(total[1 - main], nodes[child].need[1 - main]);
        count += 1;
    }
    if (count > 1) total[main] +|= node.box.gap *| (count - 1);
    return total;
}

/// What is left along the axis once each child has what it needs, and the weights that share it; or what is `over`.
const Room = struct { left: i32, weights: u32, over: i32 };

fn room(nodes: []const Node, index: u32, length: i32) Room {
    const node = nodes[index];
    const main = mainOf(node.box.axis);
    var used: i32 = 0;
    var count: i32 = 0;
    var weights: u32 = 0;
    var child = node.first;
    while (child != none) : (child = nodes[child].next) {
        if (nodes[child].box.layer) continue;
        used +|= nodes[child].need[main];
        count += 1;
        if (sizeOf(nodes[child].box, main) == .grow) weights += sizeOf(nodes[child].box, main).grow;
    }
    if (count > 1) used +|= node.box.gap *| (count - 1);
    return .{ .left = @max(length -| used, 0), .weights = weights, .over = @max(used -| length, 0) };
}

/// Where the first child starts along the axis, and what goes between two.
fn spacing(justify: Justify, left: i32, count: i32) [2]i32 {
    return switch (justify) {
        .start => .{ 0, 0 },
        .center => .{ @divFloor(left, 2), 0 },
        .end => .{ left, 0 },
        .between => if (count > 1) .{ 0, @divFloor(left, count - 1) } else .{ 0, 0 },
    };
}

fn place(nodes: []Node, index: u32, rect: Rect) void {
    nodes[index].rect = rect;
    const box = nodes[index].box;
    const inner: Rect = .{
        .x = rect.x +| box.padding.left,
        .y = rect.y +| box.padding.top,
        .w = @max(rect.w -| box.padding.left -| box.padding.right, 0),
        .h = @max(rect.h -| box.padding.top -| box.padding.bottom, 0),
    };
    const last = if (box.shrinks) @max(childrenNeed(nodes, index)[1] -| inner.h, 0) else box.scroll[1];
    placeChildren(nodes, index, .{ .x = inner.x -| box.scroll[0], .y = inner.y -| @min(box.scroll[1], last), .w = inner.w, .h = inner.h });
}

fn placeChildren(nodes: []Node, index: u32, inner: Rect) void {
    const box = nodes[index].box;
    const main = mainOf(box.axis);
    const length = if (main == 0) inner.w else inner.h;
    const left = room(nodes, index, length);
    const count = childCount(nodes, index);
    const start = spacing(if (left.weights > 0) .start else box.justify, left.left, count);
    var pen: i32 = (if (main == 0) inner.x else inner.y) +| start[0];
    const uncapped = uncappedShare(nodes, index, main, left);
    var share = uncapped;
    var over = left.over;
    var child = nodes[index].first;
    while (child != none) : (child = nodes[child].next) {
        if (nodes[child].box.layer) {
            place(nodes, child, nodes[index].rect);
            continue;
        }
        const need = nodes[child].need[main];
        const given = if (nodes[child].box.shrinks) @min(over, need) else 0;
        over -= given;
        const along = need - given +| (uncapped.capped(nodes[child], main) orelse share.take(sizeOf(nodes[child].box, main)));
        place(nodes, child, oriented(main, .{ pen, along }, crossOf(nodes[child], box.cross, main, inner)));
        pen +|= along +| box.gap +| start[1];
    }
}

/// The rectangle of start and length `along` the axis `main` and `across` it.
fn oriented(main: usize, along: [2]i32, across: [2]i32) Rect {
    if (main == 0) return .{ .x = along[0], .y = across[0], .w = along[1], .h = across[1] };
    return .{ .x = across[0], .y = along[0], .w = across[1], .h = along[1] };
}

fn childCount(nodes: []const Node, index: u32) i32 {
    var count: i32 = 0;
    var child = nodes[index].first;
    while (child != none) : (child = nodes[child].next) count += @intFromBool(!nodes[child].box.layer);
    return count;
}

/// The room left, handed out by weight; the last to grow takes what rounding left.
const Share = struct {
    left: i32,
    weights: u32,

    fn take(self: *Share, size: Size) i32 {
        if (size != .grow or self.weights == 0) return 0;
        const weight = size.grow;
        const part: i32 = if (weight >= self.weights) self.left else @intCast(@divFloor(@as(i64, self.left) * weight, self.weights));
        self.left -= part;
        self.weights -= weight;
        return part;
    }

    /// What `node` takes when its share would make it bigger than its `max`: the room up to it; none when it is not.
    fn capped(self: Share, node: Node, main: usize) ?i32 {
        const size = sizeOf(node.box, main);
        if (size != .grow) return null;
        const most = @max(node.box.max[main] -| node.need[main], 0);
        return if (@as(i64, most) * self.weights < @as(i64, self.left) * size.grow) most else null;
    }
};

/// The room for the children that grow freely, once those that stop at their `max` took theirs: what these leave goes to
/// the others, which may stop at their own too.
fn uncappedShare(nodes: []const Node, index: u32, main: usize, whole: Room) Share {
    var found: Share = .{ .left = whole.left, .weights = whole.weights };
    while (true) {
        var next: Share = .{ .left = whole.left, .weights = whole.weights };
        var child = nodes[index].first;
        while (child != none) : (child = nodes[child].next) {
            if (nodes[child].box.layer) continue;
            const most = found.capped(nodes[child], main) orelse continue;
            next.left -= most;
            next.weights -= sizeOf(nodes[child].box, main).grow;
        }
        if (next.weights == found.weights) return next;
        found = next;
    }
}

/// Start and length of `node` across its parent's axis.
fn crossOf(node: Node, alignment: Align, main: usize, inner: Rect) [2]i32 {
    const cross = 1 - main;
    const start = if (cross == 0) inner.x else inner.y;
    const length = if (cross == 0) inner.w else inner.h;
    const own = sizeOf(node.box, cross);
    const fills = own == .grow or (alignment == .stretch and own != .fixed);
    const need = if (node.box.shrinks and cross == 1) @min(node.need[cross], length) else node.need[cross];
    const size = if (fills) clampTo(node.box, cross, @max(length, need)) else need;
    const free = length -| size;
    return switch (alignment) {
        .start, .stretch => .{ start, size },
        .center => .{ start +| @divFloor(free, 2), size },
        .end => .{ start +| free, size },
    };
}
