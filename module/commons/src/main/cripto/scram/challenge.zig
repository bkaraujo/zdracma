//! Reading what the server asks: `r=<nonce>,s=<salt>,i=<rounds>`.
const std = @import("std");
const base64 = std.base64.standard;

const types = @import("cripto/scram/types.zig");
const Challenge = types.Challenge;
const Error = types.Error;

pub fn salt(self: *const Challenge) []const u8 {
    return self.salt_buffer[0..self.salt_len];
}

pub fn parse(text: []const u8) !Challenge {
    var parts = std.mem.splitScalar(u8, text, ',');
    const nonce = try attribute(parts.next(), "r=");
    const encoded = try attribute(parts.next(), "s=");
    const rounds = try attribute(parts.next(), "i=");
    var result: Challenge = .{ .nonce = nonce, .salt_buffer = undefined, .salt_len = 0, .rounds = 0 };
    result.salt_len = try base64.Decoder.calcSizeForSlice(encoded);
    if (result.salt_len > result.salt_buffer.len) return Error.MalformedChallenge;
    try base64.Decoder.decode(result.salt_buffer[0..result.salt_len], encoded);
    result.rounds = try std.fmt.parseInt(u32, rounds, 10);
    if (result.rounds > types.max_rounds) return Error.MalformedChallenge;
    return result;
}

fn attribute(part: ?[]const u8, prefix: []const u8) Error![]const u8 {
    const text = part orelse return Error.MalformedChallenge;
    if (!std.mem.startsWith(u8, text, prefix)) return Error.MalformedChallenge;
    return text[prefix.len..];
}
