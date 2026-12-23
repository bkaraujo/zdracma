//! What a screen computed of the ledger (a report of the year), kept between frames: each event (a move of the
//! pointer) draws a frame, and the report reads the whole ledger. It is computed again only when what it depends on
//! changes: the ledger read, its version, the year of the top bar or the day.
const std = @import("std");

const date = @import("domain/shared/date.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;

/// What the value depends on: the ledger read and its version, the year and the day (the months gone by).
pub const Key = struct { ledger: usize, book: u64, year: u16, today: date.Date };

pub fn keyOf(context: *const Context) Key {
    return .{
        .ledger = @intFromPtr(context.book.ledger()),
        .book = context.book.version,
        .year = context.period.year,
        .today = context.today,
    };
}

pub fn Kept(comptime T: type) type {
    return struct {
        const Self = @This();

        /// Where the value lives; emptied when it is computed again.
        arena: std.heap.ArenaAllocator,
        key: ?Key = null,
        value: T = undefined,

        pub fn init(gpa: std.mem.Allocator) Self {
            return .{ .arena = .init(gpa) };
        }

        pub fn deinit(self: *Self) void {
            self.arena.deinit();
        }

        /// The value kept, or `compute` (given the context with the arena as its scratch) run again when the key
        /// changed.
        pub fn get(self: *Self, context: *const Context, compute: anytype) !*const T {
            const key = keyOf(context);
            if (self.key) |old| {
                if (std.meta.eql(old, key)) return &self.value;
            }
            self.key = null;
            _ = self.arena.reset(.retain_capacity);
            var lasting = context.*;
            lasting.scratch = self.arena.allocator();
            self.value = try compute(&lasting);
            self.key = key;
            return &self.value;
        }
    };
}
