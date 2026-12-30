//! The names HTML takes. They are written unescaped, so nothing else may pass.
const std = @import("std");

/// `[A-Za-z][A-Za-z0-9-]*`
pub fn isTag(name: []const u8) bool {
    if (name.len == 0 or !std.ascii.isAlphabetic(name[0])) return false;
    for (name[1..]) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return false;
    return true;
}

/// `[A-Za-z_:@][A-Za-z0-9_:.@-]*`: space, `=`, quotes, `<`, `>` and `/` would inject markup.
pub fn isAttribute(name: []const u8) bool {
    if (name.len == 0 or !(std.ascii.isAlphabetic(name[0]) or std.mem.indexOfScalar(u8, "_:@", name[0]) != null)) return false;
    for (name[1..]) |c| if (!std.ascii.isAlphanumeric(c) and std.mem.indexOfScalar(u8, "_:.@-", c) == null) return false;
    return true;
}
