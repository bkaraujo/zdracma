//! Lengths in code points.
const std = @import("std");

/// Code points; of text that is not UTF-8, bytes.
pub fn length(text: []const u8) usize {
    return std.unicode.utf8CountCodepoints(text) catch text.len;
}

/// The first `limit` code points at most; of text that is not UTF-8, bytes.
pub fn cut(text: []const u8, limit: usize) []const u8 {
    if (!std.unicode.utf8ValidateSlice(text)) return text[0..@min(text.len, limit)];
    var codes = std.unicode.Utf8View.initUnchecked(text).iterator();
    for (0..limit) |_| _ = codes.nextCodepointSlice() orelse return text;
    return text[0..codes.i];
}
