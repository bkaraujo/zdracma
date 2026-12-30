//! AES in CBC, as the documents use it.
const std = @import("std");
const Aes128 = std.crypto.core.aes.Aes128;
const Aes256 = std.crypto.core.aes.Aes256;
const Allocator = std.mem.Allocator;

/// `Unreadable`: the data is not whole blocks after its vector, or its padding is wrong.
pub const Error = error{Unreadable} || Allocator.Error;

fn blocks(comptime Aes: type, key: *const [Aes.key_bits / 8]u8, iv: [16]u8, data: []const u8, out: []u8) void {
    const context = Aes.initDec(key.*);
    var previous = iv;
    var at: usize = 0;
    while (at < data.len) : (at += 16) {
        const block = data[at..][0..16].*;
        context.decrypt(out[at..][0..16], &block);
        for (out[at..][0..16], previous) |*byte, before| byte.* ^= before;
        previous = block;
    }
}

/// The first 16 bytes are the vector; the padding of PKCS#7 is taken out. No bytes at all are an empty text, as some
/// writers leave an empty string or stream. `key` has 16 or 32 bytes.
pub fn decrypt(a: Allocator, key: []const u8, data: []const u8) Error![]const u8 {
    if (data.len == 0) return "";
    if (data.len < 16 or data.len % 16 != 0) return error.Unreadable;
    const result = try a.alloc(u8, data.len - 16);
    const iv = data[0..16].*;
    if (key.len == 16) {
        blocks(Aes128, key[0..16], iv, data[16..], result);
    } else {
        blocks(Aes256, key[0..32], iv, data[16..], result);
    }
    if (result.len == 0) return result;
    const padding = result[result.len - 1];
    if (padding == 0 or padding > 16 or padding > result.len) return error.Unreadable;
    return result[0 .. result.len - padding];
}

/// The key of a file, of AES-256 with a vector of zeros and without padding.
pub fn unwrap(key: *const [32]u8, wrapped: *const [32]u8, out: *[32]u8) void {
    blocks(Aes256, key, @splat(0), wrapped, out);
}
