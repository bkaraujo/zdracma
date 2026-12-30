//! The numbers written in a message: lengths, sizes of chunks and escapes.
const std = @import("std");

/// The digits of `text` and nothing else: no sign nor `_`, which `parseInt` takes and a proxy in front reads otherwise.
pub fn number(text: []const u8, base: u8) error{BadRequest}!usize {
    for (text) |char| {
        if (!std.ascii.isAlphanumeric(char)) return error.BadRequest;
    }
    return std.fmt.parseInt(usize, text, base) catch error.BadRequest;
}
