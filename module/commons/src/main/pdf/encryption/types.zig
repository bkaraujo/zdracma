//! The types of `pdf/encryption`, with their constant. The functions are in the other files of the directory; a type names
//! the ones that are its methods.
const std = @import("std");

const ciphers = @import("pdf/encryption/cipher.zig");
const hash6 = @import("pdf/encryption/hash6.zig");

/// `Password`: the document is encrypted and the password given is not that of the user. `Unreadable`: it is broken, or
/// encrypted in a way not read here.
pub const Error = error{ Unreadable, Password } || std.mem.Allocator.Error;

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

    pub const decrypt = ciphers.decrypt;
};

/// The hash of the last round of `hash6`: its first `size` bytes, 32, 48 or 64 as the function that made it.
pub const Round = struct {
    digest: [64]u8 = undefined,
    size: usize = 32,

    pub const value = hash6.value;
    pub const next = hash6.next;
};
