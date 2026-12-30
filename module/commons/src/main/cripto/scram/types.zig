//! The types of `cripto/scram`, with their constants. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const std = @import("std");

const challenges = @import("cripto/scram/challenge.zig");
const clients = @import("cripto/scram/client.zig");

/// The name PostgreSQL knows this mechanism by: sent when signing in, and the start of a verifier.
pub const mechanism = "SCRAM-SHA-256";

/// The rounds PostgreSQL uses by default for a password it keeps.
pub const default_rounds: u32 = 4096;

/// The most rounds taken from a server: they are work of this side, and one that asks for billions would hold it for hours.
pub const max_rounds: u32 = 1_000_000;

/// Enough for any verifier of `verifier`.
pub const verifier_max = 160;

/// Bytes of a key, a signature or a proof.
pub const digest_length = std.crypto.hash.sha2.Sha256.digest_length;

/// `AuthenticationFailed`: the server did not prove it knows the password. `MalformedChallenge`: what it asked is not
/// in the form expected, does not continue our nonce, or takes more than `max_rounds`.
pub const Error = error{ AuthenticationFailed, MalformedChallenge };

/// One sign-in: `first`, then `final` with the challenge, then `verify` with the answer. The messages are slices of its
/// own buffers, valid while it stays in place.
pub const Client = struct {
    nonce: [24]u8,
    first_buffer: [64]u8 = undefined,
    final_buffer: [256]u8 = undefined,
    server_signature: [digest_length]u8 = undefined,

    pub const init = clients.init;
    pub const first = clients.first;
    pub const final = clients.final;
    pub const verify = clients.verify;
};

/// The answer of the server to `first`: `nonce` is a slice of its text, the salt is decoded here.
pub const Challenge = struct {
    nonce: []const u8,
    salt_buffer: [64]u8,
    salt_len: usize,
    rounds: u32,

    pub const parse = challenges.parse;
    pub const salt = challenges.salt;
};
