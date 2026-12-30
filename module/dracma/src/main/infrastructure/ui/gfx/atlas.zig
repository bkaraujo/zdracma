//! The glyph atlas: one channel of coverage where glyph bitmaps are packed in shelves, and evicted one by one, the
//! least recently used first, when a new one does not fit. A glyph used in the current frame is never evicted: the
//! frame's list already draws it. Knows nothing of fonts.
const std = @import("std");
const Allocator = std.mem.Allocator;

const commands = @import("infrastructure/ui/gfx/commands.zig");
const GlyphKey = commands.GlyphKey;
const sources = @import("infrastructure/ui/gfx/sources.zig");

/// Where a glyph is in the atlas, and where it goes from the pen.
pub const Entry = struct { x: u16, y: u16, width: u16, height: u16, left: i16, top: i16 };

/// Coverage of a glyph to put in, row after row.
pub const Bitmap = struct { pixels: []const u8, width: u16, height: u16, left: i16, top: i16 };

/// `AtlasFull`: what is in the way is all used in this frame; `GlyphTooLarge`: it would not fit even in an empty atlas.
pub const Error = error{ AtlasFull, GlyphTooLarge } || Allocator.Error;

/// Free space between glyphs, in pixels.
pub const margin = 1;
/// Shelves are this many pixels tall, or a multiple.
pub const shelf_step = 4;

/// Free pixels of a shelf, from `x`.
const Span = struct { x: u16, width: u16 };

/// A row of glyphs of about the same height; `free` holds its free spans, by `x`, apart.
const Shelf = struct { y: u16, height: u16, free: std.ArrayList(Span) };

/// A glyph in the atlas: the frame it was last used in, and the `clock` of that use.
const Slot = struct { entry: Entry, frame: u32, used: u64 };

/// Owns its pixels, `width` × `height`, one byte of coverage each.
pub const Atlas = struct {
    pixels: []u8,
    width: u16,
    height: u16,
    /// By `y`.
    shelves: std.ArrayList(Shelf) = .empty,
    entries: std.AutoHashMapUnmanaged(GlyphKey, Slot) = .empty,
    frame: u32 = 0,
    /// Grows at each use; the slot with the smallest `used` is the least recently used.
    clock: u64 = 0,

    pub fn init(gpa: Allocator, width: u16, height: u16) Allocator.Error!Atlas {
        const pixels = try gpa.alloc(u8, @as(usize, width) * height);
        @memset(pixels, 0);
        return .{ .pixels = pixels, .width = width, .height = height };
    }

    pub fn deinit(self: *Atlas, gpa: Allocator) void {
        for (self.shelves.items) |*shelf| shelf.free.deinit(gpa);
        self.shelves.deinit(gpa);
        self.entries.deinit(gpa);
        gpa.free(self.pixels);
    }

    /// From here on, what `get` and `put` touch is protected from eviction.
    pub fn beginFrame(self: *Atlas) void {
        self.frame +%= 1;
    }

    /// The glyph, marked as used in this frame.
    pub fn get(self: *Atlas, key: GlyphKey) ?Entry {
        const slot = self.entries.getPtr(key) orelse return null;
        self.touch(slot);
        return slot.entry;
    }

    fn touch(self: *Atlas, slot: *Slot) void {
        self.clock += 1;
        slot.used = self.clock;
        slot.frame = self.frame;
    }

    /// Puts the glyph in, evicting the least recently used ones from before this frame until it fits. A key already in
    /// gives the entry it has. An empty bitmap takes no space.
    pub fn put(self: *Atlas, gpa: Allocator, key: GlyphKey, bitmap: Bitmap) Error!Entry {
        if (self.get(key)) |entry| return entry;
        try self.entries.ensureUnusedCapacity(gpa, 1);
        const entry = try self.place(gpa, bitmap);
        for (0..entry.height) |row| {
            const to = self.pixels[(@as(usize, entry.y) + row) * self.width + entry.x ..][0..entry.width];
            @memcpy(to, bitmap.pixels[row * bitmap.width ..][0..entry.width]);
        }
        const slot = self.entries.getOrPutAssumeCapacity(key).value_ptr;
        slot.entry = entry;
        self.touch(slot);
        return entry;
    }

    fn place(self: *Atlas, gpa: Allocator, bitmap: Bitmap) Error!Entry {
        const size = dimensions(bitmap);
        if (@as(u32, size[0]) + margin > self.width or @as(u32, size[1]) + margin > self.height) return error.GlyphTooLarge;
        var entry: Entry = .{ .x = 0, .y = 0, .width = size[0], .height = size[1], .left = bitmap.left, .top = bitmap.top };
        if (size[1] == 0) return entry;
        const at = try self.find(gpa, size[0] + margin, size[1] + margin);
        entry.x = at[0];
        entry.y = at[1];
        return entry;
    }

    /// The coverage of an entry, a view into the atlas.
    pub fn coverage(self: *const Atlas, entry: Entry) sources.Coverage {
        const start = @as(usize, entry.y) * self.width + entry.x;
        const size = if (entry.height == 0) 0 else (@as(usize, entry.height) - 1) * self.width + entry.width;
        return .{
            .pixels = self.pixels[start..][0..size],
            .width = entry.width,
            .height = entry.height,
            .stride = self.width,
            .left = entry.left,
            .top = entry.top,
        };
    }

    /// A free place of `width` × `height`, evicting until there is one.
    fn find(self: *Atlas, gpa: Allocator, width: u16, height: u16) Error![2]u16 {
        while (true) {
            if (self.inShelves(width, height)) |at| return at;
            if (try self.newShelf(gpa, width, height)) |at| return at;
            try self.evict(gpa);
        }
    }

    /// In the first shelf as tall as the glyph, and at most one step taller than it rounded up, with a span for it.
    fn inShelves(self: *Atlas, width: u16, height: u16) ?[2]u16 {
        const tallest = rounded(height, self.height) + shelf_step;
        for (self.shelves.items) |*shelf| {
            if (shelf.height < height or shelf.height > tallest) continue;
            if (take(&shelf.free, width)) |x| return .{ x, shelf.y };
        }
        return null;
    }

    /// A shelf in the first gap between the others tall enough for it; null when there is none.
    fn newShelf(self: *Atlas, gpa: Allocator, width: u16, height: u16) Allocator.Error!?[2]u16 {
        const tall = rounded(height, self.height);
        try self.shelves.ensureUnusedCapacity(gpa, 1);
        var top: u16 = 0;
        const index = for (self.shelves.items, 0..) |shelf, index| {
            if (shelf.y - top >= tall) break index;
            top = shelf.y + shelf.height;
        } else self.shelves.items.len;
        if (self.height - top < tall) return null;
        var free: std.ArrayList(Span) = try .initCapacity(gpa, 1);
        if (width < self.width) free.appendAssumeCapacity(.{ .x = width, .width = self.width - width });
        self.shelves.insertAssumeCapacity(index, .{ .y = top, .height = tall, .free = free });
        return .{ 0, top };
    }

    /// Takes out the least recently used glyph from before this frame and gives its span back to its shelf.
    fn evict(self: *Atlas, gpa: Allocator) Error!void {
        var oldest: ?std.AutoHashMapUnmanaged(GlyphKey, Slot).Entry = null;
        var used: u64 = std.math.maxInt(u64);
        var iterator = self.entries.iterator();
        while (iterator.next()) |found| {
            const slot = found.value_ptr;
            if (slot.frame == self.frame or slot.entry.height == 0 or slot.used >= used) continue;
            oldest = found;
            used = slot.used;
        }
        const chosen = oldest orelse return error.AtlasFull;
        const entry = chosen.value_ptr.entry;
        try self.release(gpa, entry);
        self.entries.removeByPtr(chosen.key_ptr);
    }

    /// Gives the span of `entry` back to its shelf, merged with free neighbours; an empty shelf leaves the atlas.
    fn release(self: *Atlas, gpa: Allocator, entry: Entry) Allocator.Error!void {
        const index = std.sort.lowerBound(Shelf, self.shelves.items, entry.y, shelfOrder);
        const shelf = &self.shelves.items[index];
        try shelf.free.ensureUnusedCapacity(gpa, 1);
        const span: Span = .{ .x = entry.x, .width = entry.width + margin };
        const at = for (shelf.free.items, 0..) |free, at| {
            if (free.x > span.x) break at;
        } else shelf.free.items.len;
        shelf.free.insertAssumeCapacity(at, span);
        merge(&shelf.free, at);
        if (at > 0) merge(&shelf.free, at - 1);
        if (shelf.free.items[0].width < self.width) return;
        shelf.free.deinit(gpa);
        _ = self.shelves.orderedRemove(index);
    }
};

/// Orders shelves, sorted by y, against a y.
fn shelfOrder(y: u16, shelf: Shelf) std.math.Order {
    return std.math.order(y, shelf.y);
}

/// The start of `width` taken from the left of the first free span that has it.
fn take(free: *std.ArrayList(Span), width: u16) ?u16 {
    for (free.items, 0..) |*span, index| {
        if (span.width < width) continue;
        const x = span.x;
        span.x += width;
        span.width -= width;
        if (span.width == 0) _ = free.orderedRemove(index);
        return x;
    }
    return null;
}

/// Width and height, none when either is.
fn dimensions(bitmap: Bitmap) [2]u16 {
    if (bitmap.width == 0 or bitmap.height == 0) return .{ 0, 0 };
    return .{ bitmap.width, bitmap.height };
}

/// Joins the span at `index` with the next one when they touch.
fn merge(free: *std.ArrayList(Span), index: usize) void {
    if (index + 1 >= free.items.len) return;
    const span = &free.items[index];
    const next = free.items[index + 1];
    if (span.x + span.width != next.x) return;
    span.width += next.width;
    _ = free.orderedRemove(index + 1);
}

/// `height` rounded up to the shelf step, at most the atlas.
fn rounded(height: u16, most: u16) u16 {
    return @min(std.mem.alignForward(u16, height, shelf_step), most);
}
