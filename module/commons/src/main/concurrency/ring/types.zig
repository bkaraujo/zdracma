//! The type of `concurrency/ring`. The functions are in `ring.zig`; the type names the ones that are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const rings = @import("concurrency/ring/ring.zig");

/// A bounded queue that many threads push to and pop from at once, without a lock.
pub fn Ring(comptime T: type) type {
    return struct {
        const Self = @This();

        pub const Item = T;

        /// A place of the ring; `sequence` says whose turn it is: a producer's or a consumer's, and of which lap.
        pub const Cell = struct {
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
            const cells = try rings.open(Cell, gpa, wanted);
            return .{ .cells = cells, .mask = cells.len - 1 };
        }

        pub const deinit = rings.deinit;
        pub const capacity = rings.capacity;
        pub const ready = rings.ready;
        pub const push = rings.push;
        pub const pop = rings.pop;
    };
}
