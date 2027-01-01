//! The functions of `persistence/server_ledger`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ledger.zig");
const persistence = @import("commons/persistence.zig");
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const ids = @import("domain/shared.zig").id;
const types = @import("infrastructure/persistence/server_ledger/types.zig");
const ServerLedger = types.ServerLedger;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.server_ledger";

/// Valid while `self` is.
pub fn port(self: *ServerLedger) shared.SharedLedger {
    return .{ .context = self, .load_fn = load, .part_fn = loadPart, .keep_fn = keep };
}

// Everything below needs a live server: it is tested in `test/database.zig`.

// coverage: off
fn load(context: *anyopaque, gpa: Allocator, ledger: ids.Id) anyerror!shared.Loaded {
    const self: *ServerLedger = @ptrCast(@alignCast(context));
    const me = self.me orelse return error.Denied;
    const conn = try self.link.acquire();
    return read(conn, me, gpa, ledger, .whole) catch |err| return settled(conn, err);
}

// coverage: off
fn loadPart(context: *anyopaque, gpa: Allocator, ledger: ids.Id, part: shared.Part) anyerror!shared.Loaded {
    const self: *ServerLedger = @ptrCast(@alignCast(context));
    const me = self.me orelse return error.Denied;
    const conn = try self.link.acquire();
    return read(conn, me, gpa, ledger, .{ .part = part }) catch |err| return settled(conn, err);
}

// coverage: off
pub fn read(conn: *persistence.Connection, me: ids.Id, gpa: Allocator, ledger: ids.Id, what: ServerLedger.What) !shared.Loaded {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var text: [36]u8 = undefined;
    const key = ids.text(ledger, &text);
    var who: [36]u8 = undefined;
    const reading = @import("infrastructure/persistence/finance_reading.zig");
    const found = try reading.first(arena.allocator(), conn, sql.version, &.{ key, ids.text(me, &who) }) orelse return error.NotFound;
    const version = try std.fmt.parseInt(u64, found, 10);
    const replica = switch (what) {
        .whole => try reading.read(gpa, arena.allocator(), conn, ledger, key),
        .part => |part| try reading.part(gpa, arena.allocator(), conn, .{ .ledger = ledger, .key = key, .part = part }),
    };
    return .{ .replica = replica, .version = version };
}

// coverage: off
fn keep(context: *anyopaque, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload, version: u64) anyerror!u64 {
    const self: *ServerLedger = @ptrCast(@alignCast(context));
    const conn = try self.link.acquire();
    return write(conn, self.me orelse return error.Denied, scratch, replica, payloads, version) catch |err| return settled(conn, err);
}

// coverage: off
// parameters: 6
pub fn write(
    conn: *persistence.Connection,
    me: ids.Id,
    scratch: Allocator,
    replica: *const replicas.Replica,
    payloads: []const events.Payload,
    version: u64,
) !u64 {
    var text: [36]u8 = undefined;
    var was: [20]u8 = undefined;
    var who: [36]u8 = undefined;
    const reading = @import("infrastructure/persistence/finance_reading.zig");

    const from = try std.fmt.bufPrint(&was, "{d}", .{version});
    const params = [_]persistence.Param{ ids.text(replica.ledger.id, &text), from, ids.text(me, &who) };
    const moved = try reading.first(scratch, conn, sql.advance, &params) orelse return error.Conflict;
    const writing = @import("infrastructure/persistence/finance_writing.zig");
    try writing.write(scratch, conn, replica, payloads);

    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "change kept ({d} events)", .{payloads.len});
    return std.fmt.parseInt(u64, moved, 10);
}

/// `error.Conflict` when the transaction lost to another one, or `err` as it is.
// coverage: off
fn settled(conn: *persistence.Connection, err: anyerror) anyerror {
    const rows = @import("infrastructure/persistence/access_rows.zig");
    if (err == error.Postgres and rows.contested(conn.lastCode())) return error.Conflict;
    return err;
}

/// The SQL of the version of a ledger; the rest of it is of `finance_reading` and `finance_writing`.
pub const sql = struct {
    /// No row, and nothing else of the ledger is read, when the user is not a member of it.
    pub const version = "select num_version from finance.ledger where id_ledger = $1 and exists " ++
        "(select from finance.ledger_member where cod_ledger = $1 and cod_user = $2)";
    /// One up, only from the version the change was made on and by a member who writes; no row when someone moved it first
    /// or the user no longer writes there: read again, the guard then says which.
    pub const advance = "update finance.ledger set num_version = num_version + 1, tms_updated_at = now() " ++
        "where id_ledger = $1 and num_version = $2 and exists (select from finance.ledger_member " ++
        "where cod_ledger = $1 and cod_user = $3 and txt_role in ('OWNER', 'EDITOR')) returning num_version";
};
