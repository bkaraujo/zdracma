//! The order of events.
const std = @import("std");

const types = @import("domain/replication/event/types.zig");
const Event = types.Event;
const Header = types.Header;
const Key = types.Key;

/// The total order of the events: stamp, device and id.
pub fn before(_: void, a: Event, b: Event) bool {
    return Key.of(a.header).order(.of(b.header)) == .lt;
}

pub fn of(header: Header) Key {
    return .{ .hlc = header.hlc.value(), .device = header.device, .id = header.id };
}

pub fn order(self: Key, other: Key) std.math.Order {
    const stamps = std.math.order(self.hlc, other.hlc);
    if (stamps != .eq) return stamps;
    const devices = std.mem.order(u8, &self.device, &other.device);
    return if (devices != .eq) devices else std.mem.order(u8, &self.id, &other.id);
}
