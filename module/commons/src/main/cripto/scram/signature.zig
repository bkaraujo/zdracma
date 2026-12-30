//! The keys made from a password, and what is signed with them.
const std = @import("std");
const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;

const digest_length = @import("cripto/scram/types.zig").digest_length;

/// The password after `rounds` of PBKDF2, which every key is made from.
pub fn salt(password: []const u8, salt_bytes: []const u8, rounds: u32) ![digest_length]u8 {
    var out: [digest_length]u8 = undefined;
    try std.crypto.pwhash.pbkdf2(&out, password, salt_bytes, rounds, Hmac);
    return out;
}

pub fn sign(key: *const [digest_length]u8, message: []const u8) [digest_length]u8 {
    var out: [digest_length]u8 = undefined;
    Hmac.create(&out, message, key);
    return out;
}

/// The hash of the key of the client, which the server keeps.
pub fn stored(salted: *const [digest_length]u8) [digest_length]u8 {
    var out: [digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(&sign(salted, "Client Key"), &out, .{});
    return out;
}

/// The proof of the client: its key, hidden by the signature of the message.
pub fn prove(salted: *const [digest_length]u8, message: []const u8) [digest_length]u8 {
    var proof = sign(&stored(salted), message);
    for (&proof, sign(salted, "Client Key")) |*byte, key| byte.* ^= key;
    return proof;
}
