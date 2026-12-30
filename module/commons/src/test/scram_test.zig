const std = @import("std");
const base64 = std.base64.standard;

const cripto = @import("cripto.zig");
const Reference = @import("scram_reference.zig").Reference;

const random: [18]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 };

const password = "pencil";

fn exchange(client: *cripto.scram.Client) !struct { reference: Reference, answer: []const u8 } {
    const reference = try Reference.init(&client.nonce, password);
    return .{ .reference = reference, .answer = try client.final(password, reference.challenge()) };
}

test "the first message carries the nonce" {
    var client = cripto.scram.Client.init(random);
    const first = client.first();
    try std.testing.expect(std.mem.startsWith(u8, first, "n,,n=,r="));
    try std.testing.expect(std.mem.endsWith(u8, first, &client.nonce));
}

test "the final message holds the proof of the RFC" {
    var client = cripto.scram.Client.init(random);
    const result = try exchange(&client);
    try std.testing.expect(std.mem.startsWith(u8, result.answer, "c=biws,r="));
    try std.testing.expect(std.mem.endsWith(u8, result.answer, &result.reference.proof));
}

test "accepts the signature of a server that knows the password" {
    var client = cripto.scram.Client.init(random);
    const result = try exchange(&client);
    var answer: [48]u8 = undefined;
    try client.verify(try std.fmt.bufPrint(&answer, "v={s}", .{&result.reference.signature}));
}

test "refuses a signature that is wrong or missing" {
    var client = cripto.scram.Client.init(random);
    _ = try exchange(&client);
    try std.testing.expectError(cripto.scram.Error.AuthenticationFailed, client.verify("e=invalid-proof"));
    try std.testing.expectError(cripto.scram.Error.AuthenticationFailed, client.verify("v=AAAA"));
}

test "refuses a nonce that does not extend the client one" {
    var client = cripto.scram.Client.init(random);
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, "r=other,s=MDEyMw==,i=4096"));
}

test "refuses a malformed challenge" {
    var client = cripto.scram.Client.init(random);
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, ""));
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, "r=x"));
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, "r=x,s=MDEyMw=="));
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, "r=x,s=MDEyMw==,j=1"));
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, "r=x,s=MDEyMw==,i=1000001"));
    try std.testing.expectError(error.InvalidCharacter, client.final(password, "r=x,s=!!!!,i=1"));
    try std.testing.expectError(error.InvalidCharacter, client.final(password, "r=x,s=MDEyMw==,i=many"));
}

test "refuses a salt that does not fit" {
    var long: [120]u8 = undefined;
    var encoded: [160]u8 = undefined;
    @memset(&long, 'a');
    const salt_text = base64.Encoder.encode(&encoded, &long);
    var challenge: [256]u8 = undefined;
    const text = try std.fmt.bufPrint(&challenge, "r=x,s={s},i=1", .{salt_text});
    var client = cripto.scram.Client.init(random);
    try std.testing.expectError(cripto.scram.Error.MalformedChallenge, client.final(password, text));
}

test "the verifier PostgreSQL keeps of a password" {
    var out: [cripto.scram.verifier_max]u8 = undefined;
    const salt: [16]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };
    const kept = try cripto.scram.verifier(&out, password, salt, cripto.scram.default_rounds);
    try std.testing.expectEqualStrings(
        "SCRAM-SHA-256$4096:AQIDBAUGBwgJCgsMDQ4PEA==$B9Mb8TSkDsvpddTD0BDmSDpJAo08+gvK8zcSCGRjCZw=:0z4kjgndRyJQnA93HtYE376F1vMDI59QM1nDcPyu8Rw=",
        kept,
    );
    try std.testing.expectError(error.WeakParameters, cripto.scram.verifier(&out, password, salt, 0));
}
