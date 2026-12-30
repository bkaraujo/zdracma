//! Client side of SCRAM-SHA-256 (RFC 5802 / 7677), without channel binding, as PostgreSQL asks for it.

const std = @import("std");
const Hmac = std.crypto.auth.hmac.sha2.HmacSha256;
const Sha256 = std.crypto.hash.sha2.Sha256;
const base64 = std.base64.standard;
const digest = Sha256.digest_length;

/// The name PostgreSQL knows this mechanism by: sent when signing in, and the start of a verifier.
pub const mechanism = "SCRAM-SHA-256";
/// `n,,` in base64: no channel binding.
const binding = "c=biws";

/// `AuthenticationFailed`: the server did not prove it knows the password. `MalformedChallenge`: what it asked is not
/// in the form expected, does not continue our nonce, or takes more than `max_rounds`.
pub const Error = error{ AuthenticationFailed, MalformedChallenge };

/// One sign-in: `first`, then `final` with the challenge, then `verify` with the answer. The messages are slices of its
/// own buffers, valid while it stays in place.
pub const Client = struct {
    nonce: [24]u8,
    first_buffer: [64]u8 = undefined,
    final_buffer: [256]u8 = undefined,
    server_signature: [digest]u8 = undefined,

    pub fn init(random: [18]u8) Client {
        var nonce: [24]u8 = undefined;
        _ = base64.Encoder.encode(&nonce, &random);
        return .{ .nonce = nonce };
    }

    /// `n,,n=,r=<nonce>`: PostgreSQL takes the user from the startup message.
    pub fn first(self: *Client) []const u8 {
        const prefix = "n,,n=,r=";
        @memcpy(self.first_buffer[0..prefix.len], prefix);
        @memcpy(self.first_buffer[prefix.len..][0..self.nonce.len], &self.nonce);
        return self.first_buffer[0 .. prefix.len + self.nonce.len];
    }

    /// The answer to `r=..,s=..,i=..`.
    pub fn final(self: *Client, password: []const u8, challenge: []const u8) ![]const u8 {
        const server = try Challenge.parse(challenge);
        if (!std.mem.startsWith(u8, server.nonce, &self.nonce)) return Error.MalformedChallenge;
        var salted: [digest]u8 = undefined;
        try std.crypto.pwhash.pbkdf2(&salted, password, server.salt(), server.rounds, Hmac);
        var without_proof: [160]u8 = undefined;
        const head = try std.fmt.bufPrint(&without_proof, binding ++ ",r={s}", .{server.nonce});
        var message_buffer: [512]u8 = undefined;
        const message = try std.fmt.bufPrint(&message_buffer, "n=,r={s},{s},{s}", .{ &self.nonce, challenge, head });
        var proof: [base64.Encoder.calcSize(digest)]u8 = undefined;
        _ = base64.Encoder.encode(&proof, &clientProof(&salted, message));
        self.server_signature = sign(&sign(&salted, "Server Key"), message);
        return std.fmt.bufPrint(&self.final_buffer, "{s},p={s}", .{ head, &proof });
    }

    /// Checks `v=<signature>`: the server knows the password too.
    pub fn verify(self: *const Client, answer: []const u8) Error!void {
        if (!std.mem.startsWith(u8, answer, "v=")) return Error.AuthenticationFailed;
        var expected: [base64.Encoder.calcSize(digest)]u8 = undefined;
        _ = base64.Encoder.encode(&expected, &self.server_signature);
        if (!std.mem.eql(u8, answer[2..], &expected)) return Error.AuthenticationFailed;
    }
};

/// The rounds PostgreSQL uses by default for a password it keeps.
pub const default_rounds: u32 = 4096;

/// The most rounds taken from a server: they are work of this side, and one that asks for billions would hold it for hours.
pub const max_rounds: u32 = 1_000_000;

/// Enough for any verifier of `verifier`.
pub const verifier_max = 160;

/// What PostgreSQL keeps of a password (`SCRAM-SHA-256$<rounds>:<salt>$<StoredKey>:<ServerKey>`), worked out here so
/// that `CREATE ROLE ... PASSWORD` never carries the password itself. The password is taken as it is, as `Client` sends
/// it (no SASLprep): a password outside ASCII signs in only through this client.
pub fn verifier(out: *[verifier_max]u8, password: []const u8, salt: [16]u8, rounds: u32) ![]const u8 {
    var salted: [digest]u8 = undefined;
    try std.crypto.pwhash.pbkdf2(&salted, password, &salt, rounds, Hmac);
    var stored: [digest]u8 = undefined;
    Sha256.hash(&sign(&salted, "Client Key"), &stored, .{});
    const server = sign(&salted, "Server Key");

    var salt_text: [base64.Encoder.calcSize(16)]u8 = undefined;
    var stored_text: [base64.Encoder.calcSize(digest)]u8 = undefined;
    var server_text: [base64.Encoder.calcSize(digest)]u8 = undefined;
    const parts = .{
        rounds,
        base64.Encoder.encode(&salt_text, &salt),
        base64.Encoder.encode(&stored_text, &stored),
        base64.Encoder.encode(&server_text, &server),
    };
    return std.fmt.bufPrint(out, mechanism ++ "${d}:{s}${s}:{s}", parts);
}

fn sign(key: *const [digest]u8, message: []const u8) [digest]u8 {
    var out: [digest]u8 = undefined;
    Hmac.create(&out, message, key);
    return out;
}

fn clientProof(salted: *const [digest]u8, message: []const u8) [digest]u8 {
    const client_key = sign(salted, "Client Key");
    var stored: [digest]u8 = undefined;
    Sha256.hash(&client_key, &stored, .{});
    var proof = sign(&stored, message);
    for (&proof, client_key) |*byte, key| byte.* ^= key;
    return proof;
}

/// The answer of the server to `first`: `nonce` is a slice of its text, the salt is decoded here.
const Challenge = struct {
    nonce: []const u8,
    salt_buffer: [64]u8,
    salt_len: usize,
    rounds: u32,

    fn salt(self: *const Challenge) []const u8 {
        return self.salt_buffer[0..self.salt_len];
    }

    fn parse(text: []const u8) !Challenge {
        var parts = std.mem.splitScalar(u8, text, ',');
        const nonce = try attribute(parts.next(), "r=");
        const encoded = try attribute(parts.next(), "s=");
        const rounds = try attribute(parts.next(), "i=");
        var result: Challenge = .{ .nonce = nonce, .salt_buffer = undefined, .salt_len = 0, .rounds = 0 };
        result.salt_len = try base64.Decoder.calcSizeForSlice(encoded);
        if (result.salt_len > result.salt_buffer.len) return Error.MalformedChallenge;
        try base64.Decoder.decode(result.salt_buffer[0..result.salt_len], encoded);
        result.rounds = try std.fmt.parseInt(u32, rounds, 10);
        if (result.rounds > max_rounds) return Error.MalformedChallenge;
        return result;
    }

    fn attribute(part: ?[]const u8, prefix: []const u8) Error![]const u8 {
        const text = part orelse return Error.MalformedChallenge;
        if (!std.mem.startsWith(u8, text, prefix)) return Error.MalformedChallenge;
        return text[prefix.len..];
    }
};
