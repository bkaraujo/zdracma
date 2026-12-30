//! The standard security handler (ISO 32000-1 7.6, and revision 6 of ISO 32000-2): RC4 of 40 to 128 bits, AES of 128
//! and of 256. Only the password of the user opens.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Md5 = std.crypto.hash.Md5;

const aes = @import("cripto/aes.zig");
const rc4 = @import("cripto/rc4.zig");
const objects = @import("pdf/object.zig");
const Dict = objects.Dict;

/// `Password`: the document is encrypted and the password given is not that of the user. `Unreadable`: it is broken, or
/// encrypted in a way not read here.
pub const Error = error{ Unreadable, Password } || Allocator.Error;

/// How the strings and streams are encrypted.
pub const Method = enum { rc4, aes128, aes256 };

/// The padding of the algorithm 2 of the standard.
pub const padding = [32]u8{
    0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41, 0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08,
    0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80, 0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
};

/// The key of an open document, in the first `length` bytes of `key`; but for AES of 256 bits, each object has a key of
/// its own made from it.
pub const Cipher = struct {
    key: [32]u8 = @splat(0),
    length: u8,
    method: Method,

    /// The content of a string or stream of the object.
    pub fn decrypt(self: Cipher, a: Allocator, ref: objects.Ref, data: []const u8) Error![]const u8 {
        if (self.method == .aes256) return aes.decrypt(a, self.key[0..32], data);
        var material: [32 + 9]u8 = undefined;
        @memcpy(material[0..self.length], self.key[0..self.length]);
        var end: usize = self.length;
        std.mem.writeInt(u24, material[end..][0..3], @truncate(ref.number), .little);
        std.mem.writeInt(u16, material[end + 3 ..][0..2], ref.generation, .little);
        end += 5;
        if (self.method == .aes128) {
            material[end..][0..4].* = "sAlT".*;
            end += 4;
        }
        var digest: [16]u8 = undefined;
        Md5.hash(material[0..end], &digest, .{});
        const key = digest[0..@min(self.length + 5, 16)];
        if (self.method == .aes128) return aes.decrypt(a, key, data);
        const result = try a.dupe(u8, data);
        rc4.apply(key, result);
        return result;
    }
};

/// `id` is the first of the identifiers of the file.
pub fn open(a: Allocator, dict: Dict, id: []const u8, password: []const u8) Error!Cipher {
    if (!std.mem.eql(u8, dict.get("Filter").asName(), "Standard")) return error.Unreadable;
    const revision = dict.get("R").asIndex();
    const owner = dict.get("O").asString();
    const user = dict.get("U").asString();
    if (revision == 6) return open6(a, dict, password);
    if (revision < 2 or revision > 4 or owner.len < 32 or user.len < 32) return error.Unreadable;
    const bits = if (revision == 2) 40 else dict.get("Length").asIndex();
    const method = try methodOf(dict, revision);
    // The key of AES of 128 bits has 16 bytes, whatever the document says.
    const length: u8 = if (method == .aes128) 16 else @intCast(@min(@max(bits / 8, 5), 16));
    var cipher: Cipher = .{ .length = length, .method = method };
    keyOf(&cipher, dict, id, password);
    if (!opens(cipher, revision, id, user)) return error.Password;
    return cipher;
}

/// The method of the crypt filter of the streams.
fn methodOf(dict: Dict, revision: usize) Error!Method {
    if (revision < 4) return .rc4;
    const filter = dict.get("CF").asDict().get(dict.get("StmF").asName()).asDict();
    const method = filter.get("CFM").asName();
    if (std.mem.eql(u8, method, "V2")) return .rc4;
    return if (std.mem.eql(u8, method, "AESV2")) .aes128 else error.Unreadable;
}

/// Algorithm 2.
fn keyOf(cipher: *Cipher, dict: Dict, id: []const u8, password: []const u8) void {
    var md5 = Md5.init(.{});
    const given = @min(password.len, 32);
    md5.update(password[0..given]);
    md5.update(padding[0 .. 32 - given]);
    md5.update(dict.get("O").asString()[0..32]);
    var permissions: [4]u8 = undefined;
    const number: i64 = @intFromFloat(std.math.clamp(dict.get("P").asNumber(), -2147483648, 4294967295));
    std.mem.writeInt(u32, &permissions, @truncate(@as(u64, @bitCast(number))), .little);
    md5.update(&permissions);
    md5.update(id);
    const revision = dict.get("R").asIndex();
    if (revision >= 4 and dict.get("EncryptMetadata") == .boolean) {
        if (!dict.get("EncryptMetadata").boolean) md5.update("\xff\xff\xff\xff");
    }
    var digest: [16]u8 = undefined;
    md5.final(&digest);
    if (revision >= 3) {
        for (0..50) |_| Md5.hash(digest[0..cipher.length], &digest, .{});
    }
    @memcpy(cipher.key[0..16], &digest);
}

/// Algorithms 4 and 5: the key is right if it makes `U`.
fn opens(cipher: Cipher, revision: usize, id: []const u8, user: []const u8) bool {
    const key = cipher.key[0..cipher.length];
    if (revision == 2) {
        var expected = padding;
        rc4.apply(key, &expected);
        return std.mem.eql(u8, &expected, user[0..32]);
    }
    var md5 = Md5.init(.{});
    md5.update(&padding);
    md5.update(id);
    var expected: [16]u8 = undefined;
    md5.final(&expected);
    for (0..20) |round| {
        var turned: [16]u8 = undefined;
        for (key, turned[0..key.len]) |byte, *out| out.* = byte ^ @as(u8, @intCast(round));
        rc4.apply(turned[0..key.len], &expected);
    }
    return std.mem.eql(u8, &expected, user[0..16]);
}

/// Algorithm 2.A: the password proves itself against `U`, and then opens the key in `UE`.
fn open6(a: Allocator, dict: Dict, password: []const u8) Error!Cipher {
    const user = dict.get("U").asString();
    const wrapped = dict.get("UE").asString();
    if (user.len < 48 or wrapped.len != 32) return error.Unreadable;
    const given = password[0..@min(password.len, 127)];

    const password_hash = @import("cripto/hash6.zig");
    const proof = try password_hash.hash(a, given, user[32..40]);
    if (!std.mem.eql(u8, &proof, user[0..32])) return error.Password;
    const intermediate = try password_hash.hash(a, given, user[40..48]);
    var cipher: Cipher = .{ .length = 32, .method = .aes256 };
    aes.unwrap(&intermediate, wrapped[0..32], &cipher.key);
    return cipher;
}
