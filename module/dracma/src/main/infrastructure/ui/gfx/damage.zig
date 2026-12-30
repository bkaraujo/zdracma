//! The damage between two frames: the rectangles where the new list draws differently from the previous one, merged
//! when close. A command is known by the hash of itself and of the clip it is drawn in; the commands of the two lists
//! are paired in order, and what has no pair dirties the pixels it touches.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const Command = commands.Command;
const Rect = commands.Rect;

const Rects = std.ArrayList(Rect);

/// When rectangles are merged, to draw fewer of them.
pub const Options = struct {
    /// Past this many rectangles, one: their union.
    max_rects: u8 = 8,
    /// Two rectangles merge when they overlap, touch or are up to `merge_gap` pixels apart.
    merge_gap: i32 = 8,
};

/// A command that paints: who it is and where.
const Mark = struct { hash: u64, area: Rect };

/// The indices of the previous marks with one hash, in order; `head` is the first not yet passed.
const Queue = struct { indices: std.ArrayList(u32) = .empty, head: usize = 0 };

/// The rectangles, cut to `surface` and not empty, where `current` draws differently from `previous`; into `out`, in
/// the frame's arena. The whole surface when `previous` is empty (the first frame, or one the caller starts over).
// parameters: 6
pub fn diff(scratch: Allocator, previous: []const Command, current: []const Command, surface: Rect, options: Options, out: *Rects) !void {
    if (previous.len == 0) return out.append(scratch, surface);
    const before = try marks(scratch, previous, surface);
    const after = try marks(scratch, current, surface);
    const prefix = common(before, after, .forward);
    const suffix = common(before[prefix..], after[prefix..], .backward);
    try pair(scratch, before[prefix .. before.len - suffix], after[prefix .. after.len - suffix], out);
    merge(out, options);
}

/// The marks of the commands that paint, in order.
fn marks(scratch: Allocator, list: []const Command, surface: Rect) ![]Mark {
    var result: std.ArrayList(Mark) = try .initCapacity(scratch, list.len);
    var clips: [commands.max_depth + 1]Rect = undefined;
    clips[0] = surface;
    var depth: usize = 0;
    for (list) |command| {
        const clip = clips[depth];
        const area = switch (command) {
            .push_clip => |rect| {
                depth = @min(depth + 1, commands.max_depth);
                clips[depth] = clip.intersect(rect);
                continue;
            },
            .pop_clip => {
                depth -|= 1;
                continue;
            },
            .fill => |value| value.rect,
            .border => |value| value.rect,
            .line => |value| commands.lineBounds(value),
            .glyph => |value| value.bounds,
            .image => |value| value.dest,
        };
        result.appendAssumeCapacity(.{ .hash = hash(command, clip), .area = clip.intersect(area) });
    }
    return result.items;
}

fn hash(command: Command, clip: Rect) u64 {
    var hasher: std.hash.XxHash64 = .init(0);
    std.hash.autoHash(&hasher, command);
    std.hash.autoHash(&hasher, clip);
    return hasher.final();
}

/// How many marks the two have alike at the start, or at the end.
fn common(a: []const Mark, b: []const Mark, direction: enum { forward, backward }) usize {
    const most = @min(a.len, b.len);
    for (0..most) |n| {
        const i = if (direction == .forward) n else a.len - 1 - n;
        const j = if (direction == .forward) n else b.len - 1 - n;
        if (a[i].hash != b[j].hash) return n;
    }
    return most;
}

/// Pairs each new mark with the first previous one of the same hash after the last paired (order is kept); the areas
/// of the ones left without a pair go to `out`.
fn pair(scratch: Allocator, before: []const Mark, after: []const Mark, out: *Rects) !void {
    var queues: std.AutoHashMapUnmanaged(u64, Queue) = .empty;
    for (before, 0..) |mark, index| {
        const entry = try queues.getOrPut(scratch, mark.hash);
        if (!entry.found_existing) entry.value_ptr.* = .{};
        try entry.value_ptr.indices.append(scratch, @intCast(index));
    }
    const paired = try scratch.alloc(bool, before.len);
    @memset(paired, false);
    var last: i64 = -1;
    for (after) |mark| {
        const index = next(queues.getPtr(mark.hash), last) orelse {
            try dirty(scratch, out, mark.area);
            continue;
        };
        paired[index] = true;
        last = index;
    }
    for (before, paired) |mark, done| {
        if (!done) try dirty(scratch, out, mark.area);
    }
}

/// The first index of `queue` after `last`, taken out of it.
fn next(queue: ?*Queue, last: i64) ?u32 {
    const found = queue orelse return null;
    while (found.head < found.indices.items.len) {
        const index = found.indices.items[found.head];
        found.head += 1;
        if (index > last) return index;
    }
    return null;
}

fn dirty(scratch: Allocator, out: *Rects, area: Rect) !void {
    if (!area.isEmpty()) try out.append(scratch, area);
}

/// Merges the rectangles that are close until none are, then all of them into one if more than `max_rects` remain.
/// Also for the platform, with the rectangles the window exposes. In place, one rectangle at a time: the ones kept
/// (`rects[0..kept]`) are never close to each other; each new one swallows the kept ones it comes close to, growing,
/// until none is left close. Linear in the rectangles kept, which merging keeps few: a frame of thousands of glyphs
/// does not go quadratic (it took hundreds of milliseconds when it started the search over at every merge).
pub fn merge(rects: *Rects, options: Options) void {
    var kept: usize = 0;
    for (0..rects.items.len) |index| {
        var grown = rects.items[index];
        kept = swallow(rects.items, kept, &grown, options.merge_gap);
        rects.items[kept] = grown;
        kept += 1;
    }
    rects.shrinkRetainingCapacity(kept);
    if (rects.items.len <= options.max_rects) return;
    var whole = Rect.empty;
    for (rects.items) |rect| whole = whole.unite(rect);
    rects.items[0] = whole;
    rects.shrinkRetainingCapacity(1);
}

/// `grown` united with each of `items[0..kept]` close to it (they leave the kept, the last taking the place); the
/// search starts over only when `grown` grew. The new number kept.
fn swallow(items: []Rect, kept_in: usize, grown: *Rect, gap: i32) usize {
    var kept = kept_in;
    var at: usize = 0;
    while (at < kept) {
        if (!close(items[at], grown.*, gap)) {
            at += 1;
            continue;
        }
        grown.* = grown.unite(items[at]);
        kept -= 1;
        items[at] = items[kept];
        at = 0;
    }
    return kept;
}

/// Whether the two overlap, touch or are up to `gap` pixels apart.
fn close(a: Rect, b: Rect, gap: i32) bool {
    return !a.outset(gap +| 1).intersect(b).isEmpty();
}
