//! What the screen Administração measures of PostgreSQL, on a connection of the owner of the database: the time of a
//! `select 1`, the version of the server, the size of the database and the last migration that ran. Never fails: what
//! the server does not answer is shown as not measured (`health.Database.unmeasured`).
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;
const persistence = @import("commons/persistence.zig");

/// The least the server can answer: only its time counts.
pub const round_trip = "select 1";
/// The version of the server, the size of the database in bytes, and the last migration as `V012 · name` (empty when
/// none ran).
pub const facts =
    \\select current_setting('server_version'), pg_database_size(current_database())::text,
    \\       coalesce((select 'V' || lpad(num_version::text, 3, '0') || ' · ' || txt_name
    \\                 from app.migration order by num_version desc limit 1), '')
;

/// Whether the connection was lost while measuring: the pool then discards it.
pub const Measured = struct { database: health.Database, lost: bool = false };

/// What `conn` answers; its texts live in `scratch`.
// coverage: off
pub fn measure(scratch: Allocator, conn: *persistence.Connection) Measured {
    const time = @import("commons/time.zig");
    const start = time.clock.micros();
    conn.exec(round_trip, &.{}) catch |err| return .{ .database = .{ .unmeasured = .failed }, .lost = err == error.ConnectionLost };
    var out: health.Database = .{ .round_trip_us = time.clock.micros() - start };
    var rows = conn.query(facts, &.{}) catch |err| return .{ .database = out, .lost = err == error.ConnectionLost };
    defer rows.finish();
    const row = (rows.next() catch |err| return .{ .database = out, .lost = err == error.ConnectionLost }) orelse return .{ .database = out };
    out.version = scratch.dupe(u8, row.text(0)) catch "";
    out.size_bytes = std.fmt.parseInt(u64, row.text(1), 10) catch null;
    out.migration = scratch.dupe(u8, row.text(2)) catch "";
    return .{ .database = out };
}
