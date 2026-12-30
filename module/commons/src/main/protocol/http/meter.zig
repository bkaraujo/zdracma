//! What the server answered, minute by minute: how many requests, by the class of their status (2xx, 4xx, 5xx...), and
//! how long each took, in ranges of time (`bounds_us`). It keeps the minute running and the five before it, in a fixed
//! table of atomic counters: recording is a few `fetchAdd`, takes no lock and allocates nothing, whatever the load.
//!
//! The minute of a slot is claimed by the first request that reaches it; the counts of the minute it held six minutes
//! ago are zeroed then. A request recorded by another thread in that instant may be lost or counted in the new minute:
//! the figures are a view of the load, not an account.
//!
//! `filter` measures every request that reaches the chain of filters, from the request read to the response ready (the
//! writing of it is not counted), and counts a filter or handler that fails as a 500.
const std = @import("std");
const Allocator = std.mem.Allocator;

const message = @import("protocol/http/message.zig");
const server = @import("protocol/http/server.zig");

/// The upper bound of each range of time, in microseconds; one more range holds what passed the last.
pub const bounds_us = [_]u32{
    500,     1_000,     2_000,     5_000,     10_000,    20_000,     50_000,
    100_000, 200_000,   500_000,   1_000_000, 2_000_000, 5_000_000, 10_000_000,
};
/// Ranges of time counted: one per bound, and the one past the last bound.
pub const ranges = bounds_us.len + 1;

/// Minutes kept: the one running and the five before it.
const slots = 6;
/// Minutes a report covers: the one running and the four before it.
pub const window = 5;

/// Turns the milliseconds of the clock into the minute of a `Slot`, and back.
const ms_per_minute = 60_000;

/// The counters of one minute, in the place `minute % slots` of the table.
const Slot = struct {
    /// The minute (since the epoch of the clock) whose counts the slot holds; -1 for none yet.
    minute: std.atomic.Value(i64) = .init(-1),
    /// By the first digit of the status: 1xx to 5xx.
    classes: [5]std.atomic.Value(u32) = @splat(.init(0)),
    /// By the range of time of `rangeOf`.
    times: [ranges]std.atomic.Value(u32) = @splat(.init(0)),
};

/// One minute as a report shows it; the times are the upper bound of the range where the share falls, in
/// microseconds; null when no request was recorded, or the share passed the last bound.
pub const Minute = struct {
    /// Milliseconds of the clock of `record` when the minute began.
    start_ms: i64,
    total: u32 = 0,
    classes: [5]u32 = @splat(0),
    p50_us: ?u32 = null,
    p95_us: ?u32 = null,
    p99_us: ?u32 = null,
};

/// The figures of the last `window` minutes, each one and all together; a copy, apart from the counters.
pub const Report = struct {
    /// Oldest first; the last is the minute running.
    minutes: [window]Minute,
    /// The whole window.
    total: u32 = 0,
    classes: [5]u32 = @splat(0),
    p50_us: ?u32 = null,
    p95_us: ?u32 = null,
    p99_us: ?u32 = null,
};

/// The table of counters, shared by every thread that answers requests. It must outlive the server that runs `filter`.
pub const Meter = struct {
    slots: [slots]Slot = @splat(.{}),
    /// Where `filter` reads the time; a test gives its own.
    clock: *const fn () i64 = monotonicMicros,

    /// A request answered with `status` at `now_ms` after `micros`.
    pub fn record(self: *Meter, now_ms: i64, status: u16, micros: i64) void {
        const minute = @divFloor(now_ms, ms_per_minute);
        const slot = &self.slots[@intCast(@mod(minute, slots))];
        if (!claim(slot, minute)) return;
        const class = std.math.clamp(status / 100, 1, 5) - 1;
        _ = slot.classes[class].fetchAdd(1, .monotonic);
        _ = slot.times[rangeOf(micros)].fetchAdd(1, .monotonic);
    }

    /// The minute running at `now_ms` and the four before it.
    pub fn report(self: *const Meter, now_ms: i64) Report {
        const current = @divFloor(now_ms, ms_per_minute);
        var out: Report = .{ .minutes = undefined };
        var merged: [ranges]u32 = @splat(0);
        for (&out.minutes, 0..) |*shown, index| {
            const minute = current - (window - 1) + @as(i64, @intCast(index));
            shown.* = .{ .start_ms = minute * ms_per_minute };
            const slot = &self.slots[@intCast(@mod(minute, slots))];
            if (slot.minute.load(.acquire) != minute) continue;
            var times: [ranges]u32 = undefined;
            for (&times, &slot.times) |*kept, *counter| kept.* = counter.load(.monotonic);
            for (&shown.classes, &slot.classes) |*kept, *counter| kept.* = counter.load(.monotonic);
            shown.total = sum(&shown.classes);
            shares(times, shown);
            for (&merged, times) |*all, one| all.* += one;
            for (&out.classes, shown.classes) |*all, one| all.* += one;
        }
        out.total = sum(&out.classes);
        var whole: Minute = .{ .start_ms = 0 };
        shares(merged, &whole);
        out.p50_us = whole.p50_us;
        out.p95_us = whole.p95_us;
        out.p99_us = whole.p99_us;
        return out;
    }

    /// The first link of the chain: everything after it is measured.
    pub fn filter(self: *Meter) server.Filter {
        return .{ .context = self, .call = measure };
    }

    fn measure(context: ?*anyopaque, arena: Allocator, request: *message.Request, next: server.Next) anyerror!message.Response {
        const self: *Meter = @ptrCast(@alignCast(context));
        const start = self.clock();
        const response = next.run(arena, request) catch |err| {
            const now = self.clock();
            self.record(@divFloor(now, 1000), 500, now - start);
            return err;
        };
        const now = self.clock();
        self.record(@divFloor(now, 1000), response.status.code(), now - start);
        return response;
    }
};

/// Makes `slot` hold `minute`, zeroing what it held: false when it already holds a later one (a request recorded late).
fn claim(slot: *Slot, minute: i64) bool {
    var held = slot.minute.load(.acquire);

    const atomics = @import("concurrency/atomics.zig");
    while (held != minute) {
        if (held > minute) return false;
        held = atomics.swap(i64, &slot.minute, held, minute, .acq_rel) orelse {
            for (&slot.classes) |*counter| counter.store(0, .monotonic);
            for (&slot.times) |*counter| counter.store(0, .monotonic);
            return true;
        };
    }
    return true;
}

/// The range of `micros`: the first bound it does not pass, else the last range.
pub fn rangeOf(micros: i64) usize {
    for (bounds_us, 0..) |bound, index| {
        if (micros <= bound) return index;
    }
    return bounds_us.len;
}

/// The 50th, 95th and 99th shares of `times` into `into`.
fn shares(times: [ranges]u32, into: *Minute) void {
    into.p50_us = share(times, 50);
    into.p95_us = share(times, 95);
    into.p99_us = share(times, 99);
}

/// The bound of the range where `percent` of the requests have been answered; null without requests, or past the last.
pub fn share(times: [ranges]u32, percent: u32) ?u32 {
    const total = sum(&times);
    if (total == 0) return null;
    const wanted = (@as(u64, total) * percent + 99) / 100;
    var seen: u64 = 0;
    for (times[0..bounds_us.len], bounds_us) |count, bound| {
        seen += count;
        if (seen >= wanted) return bound;
    }
    return null;
}

fn sum(values: []const u32) u32 {
    var total: u32 = 0;
    for (values) |value| total +|= value;
    return total;
}

/// The clock of `clock.zig`, in microseconds.
// coverage: off
fn monotonicMicros() i64 {
    const clock = @import("clock.zig");

    return clock.micros();
}
