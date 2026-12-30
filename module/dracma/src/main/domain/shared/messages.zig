//! The visible text of the application, by key: the refusals of the business and every title, label, notice and error
//! message of both interfaces. It is written in `resources/*.properties`, never in the code. The files are outside the
//! binary (`infrastructure/config/message_files.zig` reads them for the refusals of the native interface) and built into
//! it too: what `text` and `fill` give, and what the web client is served, is the Portuguese of the build.
const std = @import("std");

const i18n = @import("commons/i18n.zig");

comptime {
    i18n.check(@embedFile("pt_BR.properties"), @embedFile("en_US.properties"));
}

/// The messages in Portuguese as the binary was built with them: what the web client shows.
pub const portuguese = @embedFile("pt_BR.properties");

/// The messages of `portuguese` by key, made by the compiler: `text` looks them up while it builds.
const table: std.StaticStringMap([]const u8) = block: {
    @setEvalBranchQuota(200_000_000);
    break :block .initComptime(i18n.pairs(portuguese));
};

/// The message of `key`; a key without one fails the build.
pub fn text(comptime key: []const u8) []const u8 {
    // A table of messages is one evaluation: the quota is of all its keys.
    @setEvalBranchQuota(200_000_000);
    return comptime table.get(key) orelse @compileError("i18n: no message for key " ++ key);
}

/// The message of `key` with its `{name}` placeholders filled by `args`, in `a`.
pub fn fill(a: std.mem.Allocator, comptime key: []const u8, args: []const i18n.Arg) std.mem.Allocator.Error![]u8 {
    var out: std.Io.Writer.Allocating = .init(a);
    errdefer out.deinit();
    i18n.fill(&out.writer, portuguese, text(key), args) catch return error.OutOfMemory;
    return out.toOwnedSlice();
}
