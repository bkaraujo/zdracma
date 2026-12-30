//! `Ring(T)`: a bounded queue that many threads push to and pop from at once, without a lock.
//!
//! Dmitry Vyukov's bounded MPMC queue. Each cell carries a sequence number: a producer may fill the cell of position `p`
//! when its sequence is `p`, and publishes it by setting `p + 1`; a consumer takes it then and frees it for the next
//! lap with `p + capacity`. The positions only grow (a `usize` does not wrap in practice), so a stale read is seen as a
//! sequence that does not match, never as a cell that looks free: there is no ABA.
//!
//! Lock-free, not wait-free: a producer stopped between claiming a position and publishing it holds back the consumers
//! of that one cell until it resumes. Nothing is allocated after `init`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const atomics = @import("concurrency/atomics.zig");

pub fn Ring(comptime T: type) type {
    return struct {
        const Self = @This();

        /// A place of the ring; `sequence` says whose turn it is: a producer's or a consumer's, and of which lap.
        const Cell = struct {
            sequence: std.atomic.Value(usize),
            value: T,
        };

        cells: []Cell,
        mask: usize,
        /// The next position to fill; apart from `tail` so producers and consumers do not share a cache line.
        head: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),
        /// The next position to take.
        tail: std.atomic.Value(usize) align(std.atomic.cache_line) = .init(0),

        /// Room for at least `wanted` items (rounded up to a power of two, at least 2).
        pub fn init(gpa: Allocator, wanted: usize) Allocator.Error!Self {
            const size = std.math.ceilPowerOfTwo(usize, @max(wanted, 2)) catch return error.OutOfMemory;
            const cells = try gpa.alloc(Cell, size);
            for (cells, 0..) |*cell, position| cell.* = .{ .sequence = .init(position), .value = undefined };
            return .{ .cells = cells, .mask = size - 1 };
        }

        pub fn deinit(self: *Self, gpa: Allocator) void {
            gpa.free(self.cells);
        }

        pub fn capacity(self: *const Self) usize {
            return self.cells.len;
        }

        /// Whether the next value is there to take; another thread may take it first.
        pub fn ready(self: *const Self) bool {
            const position = self.tail.load(.monotonic);
            return distance(self.cells[position & self.mask].sequence.load(.acquire), position + 1) == 0;
        }

        /// Adds `value` at the end; false when the ring is full.
        pub fn push(self: *Self, value: T) bool {
            var position = self.head.load(.monotonic);
            while (true) {
                const cell = &self.cells[position & self.mask];
                const lag = distance(cell.sequence.load(.acquire), position);
                if (lag < 0) return false;
                // A cell not yet free at this position (lag > 0) or a lost race: read the position again.
                const claimed = lag == 0 and atomics.swap(usize, &self.head, position, position + 1, .monotonic) == null;
                if (claimed) {
                    cell.value = value;
                    cell.sequence.store(position + 1, .release);
                    return true;
                }
                position = self.head.load(.monotonic);
            }
        }

        /// Takes the first value; null when the ring is empty.
        pub fn pop(self: *Self) ?T {
            var position = self.tail.load(.monotonic);
            while (true) {
                const cell = &self.cells[position & self.mask];
                const lag = distance(cell.sequence.load(.acquire), position + 1);
                if (lag < 0) return null;
                const claimed = lag == 0 and atomics.swap(usize, &self.tail, position, position + 1, .monotonic) == null;
                if (claimed) {
                    const value = cell.value;
                    cell.sequence.store(position + self.mask + 1, .release);
                    return value;
                }
                position = self.tail.load(.monotonic);
            }
        }
    };
}

/// How far `sequence` is ahead of `position`, signed: the positions wrap only after 2^63 operations.
fn distance(sequence: usize, position: usize) isize {
    return @bitCast(sequence -% position);
}
