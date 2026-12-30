//! The languages the application speaks.
const std = @import("std");

/// A language with a message file, which has its name (`pt_BR.properties`).
pub const Locale = enum {
    pt_BR,
    en_US,

    /// The one used when none is asked for, or none asked for is spoken.
    pub const default: Locale = .pt_BR;

    /// From a system locale (`en_US.UTF-8`) or an `Accept-Language` header: the first language spoken, in the
    /// order written (the `q` weights are not read).
    pub fn from(tags: []const u8) Locale {
        var items = std.mem.tokenizeScalar(u8, tags, ',');
        while (items.next()) |item| {
            const tag = std.mem.trim(u8, item, " ");
            if (speaks(tag, "pt")) return .pt_BR;
            if (speaks(tag, "en")) return .en_US;
        }
        return default;
    }

    fn speaks(tag: []const u8, language: []const u8) bool {
        if (!std.ascii.startsWithIgnoreCase(tag, language)) return false;
        return tag.len == language.len or !std.ascii.isAlphabetic(tag[language.len]);
    }
};
