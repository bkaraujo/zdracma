//! The one-use code of Criar usuário in the server mode, which proves that who types a CPF was given it by an
//! administrator: 8 characters an administrator generates for that CPF, shown once as `XXXX-XXXX`, typed with or without
//! the dash. Only its SHA-256 is kept.
const std = @import("std");

/// No 0, O, 1, I nor L, which are read one for another.
const alphabet = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
/// Characters of a code, without the dash it is shown with.
pub const len = 8;
/// How long a code is good for.
pub const lasts_ms: u64 = 24 * std.time.ms_per_hour;
/// The text of the SHA-256 of a code.
pub const Hash = [64]u8;

/// A new code of `random`, which must be a secure source; every character as likely as another.
pub fn made(random: std.Random) [len]u8 {
    var code: [len]u8 = undefined;
    for (&code) |*character| character.* = alphabet[random.uintLessThan(usize, alphabet.len)];
    return code;
}

/// `code` as it is shown, `XXXX-XXXX`.
pub fn shown(code: [len]u8) [len + 1]u8 {
    return code[0..4].* ++ "-".* ++ code[4..8].*;
}

/// What was typed as the code: dashes and spaces aside, in capitals; null when it cannot be one.
pub fn typed(text: []const u8) ?[len]u8 {
    var code: [len]u8 = undefined;
    var at: usize = 0;
    for (text) |byte| {
        if (byte == '-' or byte == ' ') continue;
        const character = std.ascii.toUpper(byte);
        if (at == len or std.mem.findScalar(u8, alphabet, character) == null) return null;
        code[at] = character;
        at += 1;
    }
    return if (at == len) code else null;
}

pub fn hash(code: [len]u8) Hash {
    var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(&code, &digest, .{});
    return std.fmt.bytesToHex(digest, .lower);
}
