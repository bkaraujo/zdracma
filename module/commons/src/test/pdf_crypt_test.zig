//! The ciphers of the standard. The documents are invented, with the password "segredo": those of RC4 of 40 and 128 bits
//! were written by Ghostscript; those of crypt filters and of AES from the standard, with OpenSSL, and checked with the
//! `pdftotext` of Poppler.
const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const refuses = std.testing.expectError;

const pdf = @import("pdf.zig");

const documents = [_][]const u8{
    @embedFile("fixtures/rc4_r2.pdf"),
    @embedFile("fixtures/rc4_r3.pdf"),
    @embedFile("fixtures/rc4_v4.pdf"),
    @embedFile("fixtures/aes128.pdf"),
    @embedFile("fixtures/aes128_nometa.pdf"),
    @embedFile("fixtures/aes256.pdf"),
};

test "opens each cipher with its password, and only with it" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    for (documents) |bytes| {
        const lines = try pdf.read(a, bytes, "segredo");
        try equalText("Segredo inventado", try lines[0].text(a));
        try refuses(error.Password, pdf.read(a, bytes, "errada"));
    }
}

fn open(a: std.mem.Allocator, source: []const u8) !@import("pdf/encryption/types.zig").Cipher {
    const handler = @import("pdf/encryption/handler.zig");
    const objects = @import("pdf/object/types.zig");
    var parser: objects.Parser = .{ .a = a, .bytes = source };
    return handler.open(a, (try parser.value()).asDict(), "id", "");
}

test "refuses a security that is not the standard one, or is incomplete" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const key = "(0123456789012345678901234567890123456789012345678)";
    const long = "/O " ++ key ++ " /U " ++ key;
    for ([_][]const u8{
        "<< /Filter /Other >>",
        "<< /Filter /Standard /R 1 " ++ long ++ " >>",
        "<< /Filter /Standard /R 5 " ++ long ++ " >>",
        "<< /Filter /Standard /R 3 /O (short) /U " ++ key ++ " >>",
        "<< /Filter /Standard /R 3 /U (short) /O " ++ key ++ " >>",
        "<< /Filter /Standard /R 4 /CF << /F << /CFM /Other >> >> /StmF /F " ++ long ++ " >>",
        "<< /Filter /Standard /R 6 /U (short) /UE (01234567890123456789012345678901) >>",
        "<< /Filter /Standard /R 6 /UE (short) " ++ long ++ " >>",
    }) |source| {
        try refuses(error.Unreadable, open(a, source));
    }
    try refuses(error.Password, open(a, "<< /Filter /Standard /R 2 /P -4 " ++ long ++ " >>"));
    try refuses(error.Password, open(a, "<< /Filter /Standard /R 4 /EncryptMetadata true /CF << /F << /CFM /V2 >> >> /StmF /F " ++ long ++ " >>"));
}

test "the key of AES of 128 bits has 16 bytes, whatever the length the document says" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const aes = documents[3];
    const at = std.mem.find(u8, aes, "/Length 128").?;
    const lying = try a.dupe(u8, aes);
    @memcpy(lying[at..][0..11], "/Length  40");
    const lines = try pdf.read(a, lying, "segredo");
    try equalText("Segredo inventado", try lines[0].text(a));
}

test "takes an identifier that is missing as empty" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const key = "(0123456789012345678901234567890123456789012345678)";
    const trailer = "/Encrypt << /Filter /Standard /R 2 /P -4 /O " ++ key ++ " /U " ++ key ++ " >>";

    const builder = @import("pdf_builder.zig");
    const bytes = try builder.build(a, &.{"<< >>"}, .{ .trailer = trailer });
    try refuses(error.Password, pdf.read(a, bytes, ""));
}

test "refuses data that AES cannot have written" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const key: [16]u8 = @splat(7);

    const cripto = @import("cripto.zig");
    try refuses(error.Unreadable, cripto.aes.decrypt(a, &key, "short"));
    try equalText("", try cripto.aes.decrypt(a, &key, ""));
    const odd: [20]u8 = @splat(1);
    try refuses(error.Unreadable, cripto.aes.decrypt(a, &key, &odd));
    const vector: [16]u8 = @splat(1);
    try equalText("", try cripto.aes.decrypt(a, &key, &vector));
    // A block whose last byte is no padding: all its values are tried until one is out of range.
    var refused: usize = 0;
    var data: [32]u8 = @splat(0);
    for (0..64) |i| {
        data[31] = @intCast(i);
        if (cripto.aes.decrypt(a, &key, &data)) |found| {
            try equal(true, found.len < 16);
        } else |_| refused += 1;
    }
    try equal(true, refused > 0);
}
