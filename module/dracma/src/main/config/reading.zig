//! Reads the settings of `application.yaml`. What is absent keeps the default; unknown keys are ignored, and the ones of
//! `http` that are no longer used are warned about.
const std = @import("std");

const serializer = @import("commons/serializer.zig");
const types = @import("config/types.zig");
const Error = types.Error;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.config";

/// The keys of `http` from when it had threads of its own; the shared ones are under `threads`.
const retired_http = [_][]const u8{ "min_idle", "max_size", "queue_size", "idle_timeout_ms" };

/// The configuration of `text`; its strings live in `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) !types.Config {
    var out: types.Config = .{};

    const yaml = @import("commons/lang/yaml.zig");
    const document = try yaml.parse(arena, text) orelse return out;
    const root = document.get("dracma") orelse serializer.Value.null;
    const server = root.get("server") orelse serializer.Value.null;
    try fill(arena, types.Admin, &out.admin, root.get("admin"));
    try fill(arena, types.Client, &out.client, root.get("client"));
    const stored = server.get("persistence") orelse serializer.Value.null;
    try fill(arena, types.Database, &out.database, stored.get("database"));

    const concurrency = @import("commons/concurrency.zig");
    try fill(arena, concurrency.PoolSettings, &out.pool, stored.get("pool"));
    try fill(arena, concurrency.ThreadPoolOptions, &out.threads, server.get("threads"));
    try fill(arena, types.Http, &out.http, server.get("http"));
    try fill(arena, types.Session, &out.session, server.get("session"));
    if (!types.reload_pause.holds(out.session.reload_pause_s)) return error.InvalidSetting;
    try fill(arena, types.Web, &out.web, server.get("web"));
    warnRetired(server.get("http"));
    return out;
}

fn warnRetired(section: ?serializer.Value) void {
    const found = section orelse return;
    const logger = @import("commons/logger.zig");
    for (retired_http) |name| {
        if (found.get(name) != null) logger.warn(module_name, "dracma.server.http.{s} is no longer used; see dracma.server.threads", .{name});
    }
}

fn fill(arena: std.mem.Allocator, comptime T: type, into: *T, section: ?serializer.Value) (Error || std.mem.Allocator.Error)!void {
    const found = section orelse return;
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, Field| {
        if (found.get(name)) |value| @field(into, name) = try convert(arena, Field, value);
    }
}

fn convert(arena: std.mem.Allocator, comptime T: type, value: serializer.Value) (Error || std.mem.Allocator.Error)!T {
    switch (T) {
        []const []const u8 => {
            if (value != .list) return error.InvalidSetting;
            const texts = try arena.alloc([]const u8, value.list.len);
            for (texts, value.list) |*text, item| text.* = if (item == .string) item.string else return error.InvalidSetting;
            return texts;
        },
        bool => return if (value == .boolean) value.boolean else error.InvalidSetting,
        []const u8 => return if (value == .string) value.string else error.InvalidSetting,
        else => {
            if (value != .int) return error.InvalidSetting;
            return std.math.cast(T, value.int) orelse error.InvalidSetting;
        },
    }
}
