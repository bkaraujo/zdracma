//! The type of `cripto/aes`. The functions are in `cbc.zig`.
const std = @import("std");

/// `Unreadable`: the data is not whole blocks after its vector, or its padding is wrong.
pub const Error = error{Unreadable} || std.mem.Allocator.Error;
