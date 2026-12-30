//! The function of `Locale`: which of the languages the application speaks is asked for.
const std = @import("std");

const types = @import("i18n/locale/types.zig");

/// From a system locale (`en_US.UTF-8`) or an `Accept-Language` header: the first language spoken, in the
/// order written (the `q` weights are not read).
pub fn from(tags: []const u8) types.Locale {
    var items = std.mem.tokenizeScalar(u8, tags, ',');
    while (items.next()) |item| {
        const tag = std.mem.trim(u8, item, " ");
        if (speaks(tag, "pt")) return .pt_BR;
        if (speaks(tag, "en")) return .en_US;
    }
    return types.Locale.default;
}

fn speaks(tag: []const u8, language: []const u8) bool {
    if (!std.ascii.startsWithIgnoreCase(tag, language)) return false;
    return tag.len == language.len or !std.ascii.isAlphabetic(tag[language.len]);
}
