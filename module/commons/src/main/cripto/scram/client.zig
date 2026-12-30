//! The messages of a sign-in, on the side of the client.
const std = @import("std");
const base64 = std.base64.standard;

const types = @import("cripto/scram/types.zig");
const Client = types.Client;
const Error = types.Error;

/// `n,,` in base64: no channel binding.
const binding = "c=biws";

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
    const server = try types.Challenge.parse(challenge);
    if (!std.mem.startsWith(u8, server.nonce, &self.nonce)) return Error.MalformedChallenge;

    const signature = @import("cripto/scram/signature.zig");
    const salted = try signature.salt(password, server.salt(), server.rounds);
    var without_proof: [160]u8 = undefined;
    const head = try std.fmt.bufPrint(&without_proof, binding ++ ",r={s}", .{server.nonce});
    var message_buffer: [512]u8 = undefined;
    const message = try std.fmt.bufPrint(&message_buffer, "n=,r={s},{s},{s}", .{ &self.nonce, challenge, head });
    var proof: [base64.Encoder.calcSize(types.digest_length)]u8 = undefined;
    _ = base64.Encoder.encode(&proof, &signature.prove(&salted, message));
    self.server_signature = signature.sign(&signature.sign(&salted, "Server Key"), message);
    return std.fmt.bufPrint(&self.final_buffer, "{s},p={s}", .{ head, &proof });
}

/// Checks `v=<signature>`: the server knows the password too.
pub fn verify(self: *const Client, answer: []const u8) Error!void {
    if (!std.mem.startsWith(u8, answer, "v=")) return Error.AuthenticationFailed;
    var expected: [base64.Encoder.calcSize(types.digest_length)]u8 = undefined;
    _ = base64.Encoder.encode(&expected, &self.server_signature);
    if (!std.mem.eql(u8, answer[2..], &expected)) return Error.AuthenticationFailed;
}
