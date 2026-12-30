//! What reading one document may spend, whatever it says: the memory asked in the whole read, and the work done, in bytes
//! read and entries gone through. A document that would spend more is refused, as one that is broken.
const std = @import("std");
const Alignment = std.mem.Alignment;
const Allocator = std.mem.Allocator;

const types = @import("pdf/budget/types.zig");
const Budget = types.Budget;

/// `child` is an arena.
pub fn init(child: Allocator, limits: types.Limits) Budget {
    return .{ .child = child, .memory = limits.memory, .work = limits.work };
}

/// `child`, while there is memory to spend.
pub fn allocator(self: *Budget) Allocator {
    return .{ .ptr = self, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
}

/// Spends `amount` of the work.
pub fn spend(self: *Budget, amount: usize) error{Unreadable}!void {
    if (amount > self.work) return error.Unreadable;
    self.work -= amount;
}

/// The window of the inflater, whose streams are read one at a time.
pub fn inflating(self: *Budget) Allocator.Error![]u8 {
    if (self.window.len == 0) self.window = try self.allocator().alloc(u8, std.compress.flate.max_window_len);
    return self.window;
}

fn take(self: *Budget, amount: usize) bool {
    if (amount > self.memory) {
        self.exhausted = true;
        return false;
    }
    self.memory -= amount;
    return true;
}

fn alloc(context: *anyopaque, len: usize, alignment: Alignment, address: usize) ?[*]u8 {
    const self: *Budget = @ptrCast(@alignCast(context));
    return if (take(self, len)) self.child.rawAlloc(len, alignment, address) else null;
}

fn resize(context: *anyopaque, memory: []u8, alignment: Alignment, len: usize, address: usize) bool {
    const self: *Budget = @ptrCast(@alignCast(context));
    const more = len -| memory.len;
    if (!take(self, more)) return false;
    if (self.child.rawResize(memory, alignment, len, address)) return true;
    self.memory += more;
    return false;
}

/// Never moves: whoever grows asks for the new place, which counts whole.
fn remap(context: *anyopaque, memory: []u8, alignment: Alignment, len: usize, address: usize) ?[*]u8 {
    return if (resize(context, memory, alignment, len, address)) memory.ptr else null;
}

fn free(context: *anyopaque, memory: []u8, alignment: Alignment, address: usize) void {
    const self: *Budget = @ptrCast(@alignCast(context));
    self.child.rawFree(memory, alignment, address);
}
