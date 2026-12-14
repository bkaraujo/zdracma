//! RC4, which only old documents still use: never to protect anything new.
const std = @import("std");

pub fn apply(key: []const u8, data: []u8) void {
    var state: [256]u8 = undefined;
    for (&state, 0..) |*s, i| s.* = @intCast(i);
    var j: u8 = 0;
    for (0..256) |i| {
        j = j +% state[i] +% key[i % key.len];
        std.mem.swap(u8, &state[i], &state[j]);
    }
    var i: u8 = 0;
    j = 0;
    for (data) |*byte| {
        i +%= 1;
        j +%= state[i];
        std.mem.swap(u8, &state[i], &state[j]);
        byte.* ^= state[state[i] +% state[j]];
    }
}
