//! The hash of the password of revision 6 (algorithm 2.B of ISO 32000-2), for the password of the user.
const std = @import("std");
const Aes128 = std.crypto.core.aes.Aes128;
const Allocator = std.mem.Allocator;
const sha2 = std.crypto.hash.sha2;

/// The hash of the last round: its first `size` bytes, 32, 48 or 64 as the function that made it.
const State = struct {
    digest: [64]u8 = undefined,
    size: usize = 32,

    fn value(self: *const State) []const u8 {
        return self.digest[0..self.size];
    }

    /// The hash of `data` chosen by the sum of its 16 first bytes.
    fn next(self: *State, data: []const u8) void {
        var sum: u32 = 0;
        for (data[0..16]) |byte| sum += byte;
        switch (sum % 3) {
            0 => self.take(sha2.Sha256, data),
            1 => self.take(sha2.Sha384, data),
            else => self.take(sha2.Sha512, data),
        }
    }

    fn take(self: *State, comptime Hash: type, data: []const u8) void {
        Hash.hash(data, self.digest[0..Hash.digest_length], .{});
        self.size = Hash.digest_length;
    }
};

fn encrypt(key: [16]u8, iv: [16]u8, data: []u8) void {
    const context = Aes128.initEnc(key);
    var previous = iv;
    var at: usize = 0;
    while (at < data.len) : (at += 16) {
        for (data[at..][0..16], previous) |*byte, before| byte.* ^= before;
        const block = data[at..][0..16].*;
        context.encrypt(data[at..][0..16], &block);
        previous = data[at..][0..16].*;
    }
}

pub fn hash(a: Allocator, password: []const u8, salt: []const u8) Allocator.Error![32]u8 {
    var state: State = .{};
    var first = sha2.Sha256.init(.{});
    first.update(password);
    first.update(salt);
    first.final(state.digest[0..32]);
    var round: usize = 0;
    while (true) {
        const one = try std.mem.concat(a, u8, &.{ password, state.value() });
        const many = try a.alloc(u8, one.len * 64);
        for (0..64) |i| @memcpy(many[i * one.len ..][0..one.len], one);
        encrypt(state.digest[0..16].*, state.digest[16..32].*, many);
        state.next(many);
        round += 1;
        if (round >= 64 and many[many.len - 1] <= round - 32) break;
    }
    return state.digest[0..32].*;
}
