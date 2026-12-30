//! The system calls of the `Reactor` over its epoll set. Linux only.
const std = @import("std");
const linux = std.os.linux;

const types = @import("concurrency/reactor/types.zig");

/// The events ready within `timeout_ms`; none when the wait was interrupted.
// coverage: off
pub fn waitEvents(epoll: linux.fd_t, events: []linux.epoll_event, timeout_ms: i32) []linux.epoll_event {
    const result = linux.epoll_wait(epoll, events.ptr, @intCast(events.len), timeout_ms);
    if (linux.errno(result) != .SUCCESS) return events[0..0];
    return events[0..result];
}

/// The epoll set and the eventfd that wakes it, already in the set.
// coverage: off
pub fn openDescriptors() error{SystemResources}![2]linux.fd_t {
    const epoll = linux.epoll_create1(linux.EPOLL.CLOEXEC);
    if (linux.errno(epoll) != .SUCCESS) return error.SystemResources;
    const waker = linux.eventfd(0, linux.EFD.CLOEXEC | linux.EFD.NONBLOCK);
    if (linux.errno(waker) != .SUCCESS) {
        _ = linux.close(@intCast(epoll));
        return error.SystemResources;
    }
    var event = linux.epoll_event{ .events = linux.EPOLL.IN, .data = .{ .u64 = types.wake_marker } };
    if (linux.errno(linux.epoll_ctl(@intCast(epoll), linux.EPOLL.CTL_ADD, @intCast(waker), &event)) != .SUCCESS) {
        _ = linux.close(@intCast(waker));
        _ = linux.close(@intCast(epoll));
        return error.SystemResources;
    }
    return .{ @intCast(epoll), @intCast(waker) };
}

/// Arms `fd` for one event of `interest` carrying the slot and its generation: changes the registration left by an
/// earlier wait, or adds the descriptor the first time.
// coverage: off
pub fn register(epoll: linux.fd_t, fd: linux.fd_t, interest: types.Interest, index: u32, generation: u32) error{Unwatchable}!void {
    const events: u32 = switch (interest) {
        .readable => linux.EPOLL.IN | linux.EPOLL.RDHUP,
        .writable => linux.EPOLL.OUT,
    };
    var event = linux.epoll_event{
        .events = events | linux.EPOLL.ONESHOT,
        .data = .{ .u64 = @as(u64, generation) << 32 | index },
    };
    switch (linux.errno(linux.epoll_ctl(epoll, linux.EPOLL.CTL_MOD, fd, &event))) {
        .SUCCESS => return,
        .NOENT => {},
        else => return error.Unwatchable,
    }
    if (linux.errno(linux.epoll_ctl(epoll, linux.EPOLL.CTL_ADD, fd, &event)) != .SUCCESS) return error.Unwatchable;
}
