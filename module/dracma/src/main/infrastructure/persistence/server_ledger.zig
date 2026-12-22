//! Adapter of the port `SharedLedger` for the server mode, on the connection of the transaction of the request (`Link`
//! of `server_access_directory.zig`): the guard of the route and the use case already checked that the user is in the
//! ledger with a role that writes. The ledger is read and kept as the standalone does (`finance_reading`,
//! `finance_writing`), by its id; keeping first moves its version one up only while it is still the one the change was
//! made on, which holds the row of the ledger until the transaction ends, so two changes of one ledger never cross.
const std = @import("std");
const Allocator = std.mem.Allocator;

const shared = @import("application/ports/shared_ledger.zig");
const logger = @import("commons/logger.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const ids = @import("domain/shared/id.zig");
const Link = @import("infrastructure/persistence/server_access_directory.zig").Link;

const module_name: []const u8 = "dracma.infrastructure.persistence";

pub const ServerLedger = struct {
    link: Link,

    /// Valid while `self` is.
    pub fn port(self: *ServerLedger) shared.SharedLedger {
        return .{ .context = self, .load_fn = load, .keep_fn = keep };
    }

    // Everything below needs a live server: it is tested in `test/database.zig`.

    // coverage: off
    fn load(context: *anyopaque, gpa: Allocator, ledger: ids.Id) anyerror!shared.Loaded {
        const self: *ServerLedger = @ptrCast(@alignCast(context));
        const conn = try self.link.acquire();
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        var text: [36]u8 = undefined;
        const key = ids.text(ledger, &text);
        const reading = @import("infrastructure/persistence/finance_reading.zig");
        const found = try reading.first(arena.allocator(), conn, sql.version, &.{key}) orelse return error.NotFound;
        const version = try std.fmt.parseInt(u64, found, 10);
        const replica = try reading.read(gpa, arena.allocator(), conn, ledger, key);
        logger.info(module_name, "ledger read ({d} transactions)", .{replica.ledger.transactions.all().len});
        return .{ .replica = replica, .version = version };
    }

    // coverage: off
    fn keep(context: *anyopaque, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload, version: u64) anyerror!u64 {
        const self: *ServerLedger = @ptrCast(@alignCast(context));
        const conn = try self.link.acquire();
        var text: [36]u8 = undefined;
        var was: [20]u8 = undefined;
        const reading = @import("infrastructure/persistence/finance_reading.zig");

        const Param = @import("commons/persistence/driver/postgresql.zig").Param;
        const params = [_]Param{ ids.text(replica.ledger.id, &text), try std.fmt.bufPrint(&was, "{d}", .{version}) };
        const moved = try reading.first(scratch, conn, sql.advance, &params) orelse return error.Conflict;
        const writing = @import("infrastructure/persistence/finance_writing.zig");
        try writing.write(scratch, conn, replica, payloads);
        logger.trace(module_name, "change kept ({d} events)", .{payloads.len});
        return std.fmt.parseInt(u64, moved, 10);
    }
};

pub const sql = struct {
    pub const version = "select num_version from finance.ledger where id_ledger = $1";
    /// One up, only from the version the change was made on; no row when someone moved it first.
    pub const advance = "update finance.ledger set num_version = num_version + 1, tms_updated_at = now() " ++
        "where id_ledger = $1 and num_version = $2 returning num_version";
};
