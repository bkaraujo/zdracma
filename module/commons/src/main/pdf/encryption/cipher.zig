//! Decrypting the strings and streams of an open document.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("pdf/encryption/types.zig");
const objects = @import("pdf/object/types.zig");

/// The content of a string or stream of the object.
pub fn decrypt(self: types.Cipher, a: Allocator, ref: objects.Ref, data: []const u8) types.Error![]const u8 {
    const cripto = @import("cripto.zig");
    if (self.method == .aes256) return cripto.aes.decrypt(a, self.key[0..32], data);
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
    std.crypto.hash.Md5.hash(material[0..end], &digest, .{});
    const key = digest[0..@min(self.length + 5, 16)];
    if (self.method == .aes128) return cripto.aes.decrypt(a, key, data);
    const result = try a.dupe(u8, data);
    cripto.rc4.apply(key, result);
    return result;
}
