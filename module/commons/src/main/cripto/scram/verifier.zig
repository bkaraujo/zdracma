//! What a server keeps of a password.
const std = @import("std");
const base64 = std.base64.standard;

const types = @import("cripto/scram/types.zig");

/// What PostgreSQL keeps of a password (`SCRAM-SHA-256$<rounds>:<salt>$<StoredKey>:<ServerKey>`), worked out here so
/// that `CREATE ROLE ... PASSWORD` never carries the password itself. The password is taken as it is, as `Client` sends
/// it (no SASLprep): a password outside ASCII signs in only through this client.
pub fn verifier(out: *[types.verifier_max]u8, password: []const u8, salt: [16]u8, rounds: u32) ![]const u8 {
    const signature = @import("cripto/scram/signature.zig");
    const salted = try signature.salt(password, &salt, rounds);
    const stored = signature.stored(&salted);
    const server = signature.sign(&salted, "Server Key");

    var salt_text: [base64.Encoder.calcSize(16)]u8 = undefined;
    var stored_text: [base64.Encoder.calcSize(types.digest_length)]u8 = undefined;
    var server_text: [base64.Encoder.calcSize(types.digest_length)]u8 = undefined;
    const parts = .{
        rounds,
        base64.Encoder.encode(&salt_text, &salt),
        base64.Encoder.encode(&stored_text, &stored),
        base64.Encoder.encode(&server_text, &server),
    };
    return std.fmt.bufPrint(out, types.mechanism ++ "${d}:{s}${s}:{s}", parts);
}
