//! The methods of `Queue`.
const std = @import("std");

const types = @import("infrastructure/ui/toolkit/input/types.zig");
const Batch = types.Batch;
const Event = types.Event;
const Frame = types.Frame;
const Queue = types.Queue;

pub fn deinit(self: *Queue, gpa: std.mem.Allocator) void {
    self.held.deinit(gpa);
    self.bytes.deinit(gpa);
}

pub fn empty(self: *const Queue) bool {
    return self.head == self.held.items.len;
}

/// Keeps `event`, its text copied. A move of the pointer right after another takes its place: only where it stopped
/// matters, and the moves that ask for no frame would pile up.
pub fn push(self: *Queue, gpa: std.mem.Allocator, event: Event) std.mem.Allocator.Error!void {
    const input = @import("infrastructure/ui/toolkit/input/input.zig");
    if (input.moves(event) and !self.empty()) {
        const last = &self.held.items[self.held.items.len - 1];
        if (input.moves(last.event)) {
            last.event = event;
            return;
        }
    }
    const text = switch (event) {
        .text, .paste => |found| found,
        else => "",
    };
    const start = self.bytes.items.len;
    try self.bytes.appendSlice(gpa, text);
    try self.held.append(gpa, .{ .event = event, .start = start, .end = self.bytes.items.len });
}

/// Hands the events of the next pass to `frame`; none left, it is ready for the next frame.
pub fn take(self: *Queue, gpa: std.mem.Allocator, frame: *Frame) std.mem.Allocator.Error!void {
    var batch: Batch = .{};
    while (self.head < self.held.items.len) : (self.head += 1) {
        const held = self.held.items[self.head];
        const text = self.bytes.items[held.start..held.end];
        const event: Event = switch (held.event) {
            .text => .{ .text = text },
            .paste => .{ .paste = text },
            else => held.event,
        };
        if (!batch.fits(event)) return;
        try frame.add(gpa, event);
    }
    self.held.clearRetainingCapacity();
    self.bytes.clearRetainingCapacity();
    self.head = 0;
}
