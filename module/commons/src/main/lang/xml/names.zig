//! The names of XML, for reading and writing them.
const std = @import("std");

pub fn isNameChar(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '-' or c == '.' or c == ':' or c >= 0x80;
}

/// A qualified name without its namespace prefix.
pub fn local(raw: []const u8) []const u8 {
    const colon = std.mem.lastIndexOfScalar(u8, raw, ':') orelse return raw;
    return raw[colon + 1 ..];
}

/// Whether `name` can be an element name: a letter, `_` or `:` first, then those and digits, `-` and `.`.
pub fn validName(name: []const u8) bool {
    if (name.len == 0 or !(std.ascii.isAlphabetic(name[0]) or name[0] == '_' or name[0] >= 0x80)) return false;
    for (name) |c| if (!isNameChar(c) or c == ':') return false;
    return true;
}
