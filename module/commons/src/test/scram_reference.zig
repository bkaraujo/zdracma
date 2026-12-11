//! The server side of SCRAM-SHA-256 (RFC 5802), written out from the RFC and apart from the client under test.

const std = @import("std");

const Sha256 = std.crypto.hash.sha2.Sha256;
const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;
const base64 = std.base64.standard;

pub const salt = "0123456789abcdef";
pub const rounds = 4096;

fn hmac(key: []const u8, message: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    Hmac.create(&out, message, key);
    return out;
}

pub const Reference = struct {
    challenge_buffer: [128]u8 = undefined,
    challenge_len: usize = 0,
    proof: [44]u8 = undefined,
    signature: [44]u8 = undefined,

    /// The exchange of a client that sent `nonce`, for `password`.
    pub fn init(nonce: []const u8, password: []const u8) !Reference {
        var self: Reference = .{};
        var encoded_salt: [24]u8 = undefined;
        const encoded = base64.Encoder.encode(&encoded_salt, salt);
        const written = try std.fmt.bufPrint(&self.challenge_buffer, "r={s}server,s={s},i={d}", .{ nonce, encoded, rounds });
        self.challenge_len = written.len;
        var salted: [32]u8 = undefined;
        try std.crypto.pwhash.pbkdf2(&salted, password, salt, rounds, Hmac);
        const client_key = hmac(&salted, "Client Key");
        var stored: [32]u8 = undefined;
        Sha256.hash(&client_key, &stored, .{});
        var head_buffer: [160]u8 = undefined;
        const head = try std.fmt.bufPrint(&head_buffer, "c=biws,r={s}server", .{nonce});
        var buffer: [512]u8 = undefined;
        const message = try std.fmt.bufPrint(&buffer, "n=,r={s},{s},{s}", .{ nonce, self.challenge(), head });
        var proof = hmac(&stored, message);
        for (&proof, client_key) |*byte, key| byte.* ^= key;
        _ = base64.Encoder.encode(&self.proof, &proof);
        _ = base64.Encoder.encode(&self.signature, &hmac(&hmac(&salted, "Server Key"), message));
        return self;
    }

    pub fn challenge(self: *const Reference) []const u8 {
        return self.challenge_buffer[0..self.challenge_len];
    }
};
