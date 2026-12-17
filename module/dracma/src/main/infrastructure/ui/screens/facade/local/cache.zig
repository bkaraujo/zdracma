//! What of the ledger the local facades share is already in memory: the chart, read alone by the Plano de contas, and
//! the transactions, read (with the chart) when a screen first needs them. In standalone this process is the only
//! writer, so what was read stays good, and the writes keep it up to date; it is read again when `ttl_ms` has passed
//! since it was read, and a write that fails drops both, so the next call reads again.
const std = @import("std");
const builtin = @import("builtin");

/// When a part of the ledger was read.
pub const Stamp = struct {
    loaded: bool = false,
    read_at: i64 = 0,
};

pub const Cache = struct {
    /// How long what was read stays good, in milliseconds; 0 reads again on every call (no cache).
    ttl_ms: u64 = std.math.maxInt(u64),
    /// Milliseconds of a clock that only goes forward.
    clock: *const fn () i64 = monotonic,
    chart: Stamp = .{},
    transactions: Stamp = .{},

    /// Whether what `stamp` tells was read less than `ttl_ms` ago.
    pub fn valid(self: *const Cache, stamp: *const Stamp) bool {
        if (!stamp.loaded) return false;
        const age: u64 = @intCast(@max(0, self.clock() - stamp.read_at));
        return age < self.ttl_ms;
    }

    /// `stamp` was just read.
    pub fn mark(self: *const Cache, stamp: *Stamp) void {
        stamp.loaded = true;
        stamp.read_at = self.clock();
    }

    pub fn drop(self: *Cache) void {
        self.chart.loaded = false;
        self.transactions.loaded = false;
    }
};

// coverage: off
fn monotonic() i64 {
    if (builtin.os.tag != .linux) return 0;
    var time: std.os.linux.timespec = undefined;
    _ = std.os.linux.clock_gettime(.MONOTONIC, &time);
    return @as(i64, time.sec) * 1000 + @divTrunc(time.nsec, 1_000_000);
}
