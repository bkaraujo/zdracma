//! The one place where a compare-and-swap is made, so the tests can make it fail.
//!
//! The optimistic loops of `concurrency/` retry when another thread changed the value between the read and the swap.
//! That retry is hard to reach by chance, so a test sets `forced_failures` and the next swaps fail as if they lost the
//! race. In a build that is not a test the knob does not exist.
//!
//! The timed waits are here too, so that the cancelation they cannot meet (nothing here cancels) is no branch of theirs.
const std = @import("std");
const builtin = @import("builtin");

/// Swaps that fail on purpose before the real ones are tried again (tests only).
pub var forced_failures: std.atomic.Value(u32) = .init(0);

/// `cmpxchgWeak` of `value`: null when it swapped, else the value found, read with the acquiring part of `success` (a
/// loop that goes on with that value sees what its writer published). May fail spuriously; call it in a loop.
pub fn swap(
    comptime T: type,
    value: *std.atomic.Value(T),
    expected: T,
    new: T,
    comptime success: std.builtin.AtomicOrder,
) ?T {
    if (comptime builtin.is_test) {
        if (lose()) return value.load(comptime failure(success));
    }
    return value.cmpxchgWeak(expected, new, success, comptime failure(success));
}

/// `cmpxchgStrong` of `value`, for a transition tried once: null when it swapped, else the value found. It never fails
/// spuriously, and `forced_failures` does not reach it.
pub fn swapStrong(
    comptime T: type,
    value: *std.atomic.Value(T),
    expected: T,
    new: T,
    comptime success: std.builtin.AtomicOrder,
) ?T {
    return value.cmpxchgStrong(expected, new, success, comptime failure(success));
}

/// Lowers `value` to `new` when `new` is smaller, retrying while other threads change it; true when it did.
pub fn lower(value: *std.atomic.Value(i64), new: i64) bool {
    var current = value.load(.seq_cst);
    while (new < current) {
        current = swap(i64, value, current, new, .seq_cst) orelse return true;
    }
    return false;
}

/// The strongest order a failed swap may read with, given the order of a successful one. Run at compile time.
// coverage: off
fn failure(comptime success: std.builtin.AtomicOrder) std.builtin.AtomicOrder {
    return switch (success) {
        .release => .monotonic,
        .acq_rel => .acquire,
        else => success,
    };
}

/// Takes one of the forced failures, if any is left. Set them only while no other thread swaps.
fn lose() bool {
    const left = forced_failures.load(.monotonic);
    if (left == 0) return false;
    forced_failures.store(left - 1, .monotonic);
    return true;
}

/// Waits on `value` while it holds `expected`, `ns` at most; wakes may be spurious, so callers look at the value again.
/// True when the whole `ns` went by, for a caller that reports a long wait.
// coverage: off
pub fn waitAtMost(io: std.Io, value: *std.atomic.Value(u32), expected: u32, ns: i96) bool {
    const timeout: std.Io.Timeout = .{ .duration = .{ .raw = .fromNanoseconds(ns), .clock = .awake } };
    const before = std.Io.Clock.awake.now(io);
    io.futexWaitTimeout(u32, &value.raw, expected, timeout) catch {};
    return before.durationTo(std.Io.Clock.awake.now(io)).toNanoseconds() >= ns;
}

/// Sleeps `ms`.
// coverage: off
pub fn nap(io: std.Io, ms: i64) void {
    std.Io.sleep(io, .fromMilliseconds(ms), .awake) catch {};
}
