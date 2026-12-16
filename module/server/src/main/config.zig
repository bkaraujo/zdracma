//! What the server reads of `application.yaml`, under `dracma.server`: `http`, `persistence.database` and
//! `persistence.pool`. What is absent keeps the default; unknown keys are ignored.

const std = @import("std");
const tree = @import("commons/serializer/tree.zig");
const pool = @import("commons/persistence/pooling/pool.zig");
const pg = @import("commons/persistence/driver/postgresql.zig");

pub const Http = struct {
    port: u16 = 8080,
    /// Worker threads kept free, ready for the next connection.
    min_idle: u16 = 2,
    /// Worker threads at once.
    max_size: u16 = 8,
    /// Accepted connections waiting for a worker.
    queue_size: u16 = 64,
    /// A worker idle for this long beyond `min_idle` ends; 0 keeps them all.
    idle_timeout_ms: u32 = 60_000,
    /// A connection silent between requests for this long is closed; 0 is no limit.
    keep_alive_timeout_ms: u32 = 30_000,
};

/// Without the password, which never goes in the file.
pub const Database = struct {
    host: []const u8 = "localhost",
    port: u16 = 5432,
    database: []const u8 = "dracma",
    user: []const u8 = "dracma",
    schema: []const u8 = "public",

    pub fn options(self: Database, password: []const u8) pg.Options {
        return .{
            .host = self.host,
            .port = self.port,
            .database = self.database,
            .user = self.user,
            .password = password,
            .schema = self.schema,
        };
    }
};

pub const Config = struct {
    database: Database = .{},
    pool: pool.Settings = .{},
    http: Http = .{},
};

pub const Error = error{InvalidSetting};

/// The configuration of `text`; its strings live in `arena`.
pub fn parse(arena: std.mem.Allocator, text: []const u8) !Config {
    var out: Config = .{};

    const yaml = @import("commons/lang/yaml.zig");
    const document = try yaml.parse(arena, text) orelse return out;
    const root = document.get("dracma") orelse tree.Value.null;
    const server = root.get("server") orelse tree.Value.null;
    const persistence = server.get("persistence") orelse tree.Value.null;
    try fill(Database, &out.database, persistence.get("database"));
    try fill(pool.Settings, &out.pool, persistence.get("pool"));
    try fill(Http, &out.http, server.get("http"));
    return out;
}

fn fill(comptime T: type, into: *T, section: ?tree.Value) Error!void {
    const found = section orelse return;
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, Field| {
        if (found.get(name)) |value| @field(into, name) = try convert(Field, value);
    }
}

fn convert(comptime T: type, value: tree.Value) Error!T {
    switch (T) {
        bool => return if (value == .boolean) value.boolean else error.InvalidSetting,
        []const u8 => return if (value == .string) value.string else error.InvalidSetting,
        else => {
            if (value != .int) return error.InvalidSetting;
            return std.math.cast(T, value.int) orelse error.InvalidSetting;
        },
    }
}
