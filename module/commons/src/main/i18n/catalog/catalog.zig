//! The functions of `Catalog`, the messages of both languages read from a directory.
const std = @import("std");
const Writer = std.Io.Writer;

const types = @import("i18n/catalog/types.zig");
const Locale = @import("i18n/locale/types.zig").Locale;
const Arg = @import("i18n/message/types.zig").Arg;
const logger = @import("logger.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.i18n.catalog";

/// The most bytes of a message file.
const limit: std.Io.Limit = .limited(1 << 20);

/// `error.Mismatch` when the files differ, so that an edited file can't leave a message out.
pub fn load(a: std.mem.Allocator, io: std.Io, dir: std.Io.Dir) !types.Catalog {
    const comparison = @import("i18n/message/comparison.zig");
    logger.trace(module_name, "catalog loading", .{});
    const pt_br = try dir.readFileAlloc(io, "pt_BR.properties", a, limit);
    errdefer a.free(pt_br);
    const en_us = try dir.readFileAlloc(io, "en_US.properties", a, limit);
    errdefer a.free(en_us);
    if (try comparison.invalid(a, pt_br, en_us)) |key| {
        logger.warn(module_name, "catalog files differ, or lack, at key {s}", .{key});
        return error.Mismatch;
    }
    return .{ .pt_br = pt_br, .en_us = en_us };
}

pub fn deinit(self: types.Catalog, a: std.mem.Allocator) void {
    logger.trace(module_name, "catalog closing", .{});
    a.free(self.pt_br);
    a.free(self.en_us);
}

/// The message file of `locale`, which the functions of `format` read.
pub fn file(self: types.Catalog, locale: Locale) []const u8 {
    return switch (locale) {
        .pt_BR => self.pt_br,
        .en_US => self.en_us,
    };
}

/// The template of `key`; a key without message is its own.
pub fn template(self: types.Catalog, locale: Locale, key: []const u8) []const u8 {
    const entries = @import("i18n/message/entries.zig");
    return entries.term(self.file(locale), key);
}

/// The message of `key` with its placeholders filled.
pub fn write(self: types.Catalog, w: *Writer, locale: Locale, key: []const u8, args: []const Arg) Writer.Error!void {
    const templates = @import("i18n/message/template.zig");
    try templates.fill(w, self.file(locale), self.template(locale, key), args);
}
