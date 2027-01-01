// coverage: off
//! The functions of `persistence/finance_ledger`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ledger.zig");
const LedgerParts = @import("application/ledger.zig").LedgerParts;
const Part = @import("application/ledger.zig").Part;
const persistence = @import("commons/persistence.zig");
const events = @import("domain/replication.zig").event;
const replicas = @import("domain/replication.zig").replica;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const types = @import("infrastructure/persistence/finance_ledger/types.zig");
const FinanceLedger = types.FinanceLedger;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.finance_ledger";

/// Valid while `self` is.
pub fn store(self: *FinanceLedger) stores.LedgerStore {
    return .{ .context = self, .load_fn = load, .persist_fn = persist };
}

/// Valid while `self` is.
pub fn parts(self: *FinanceLedger) LedgerParts {
    return .{ .context = self, .read_fn = readPart };
}

// Everything below needs a live server: the SQL and the rows are tested apart, the whole in `test/database.zig`.

pub fn load(context: *anyopaque, gpa: Allocator, ledger: Id) anyerror!replicas.Replica {
    const self: *FinanceLedger = @ptrCast(@alignCast(context));
    const guard = &self.directory.guard;
    guard.lockUncancelable(self.directory.io);
    defer guard.unlock(self.directory.io);
    const conn = try self.directory.connection();
    return self.read(conn, gpa, ledger) catch |err| if (conn.broken) error.Expired else err;
}

fn readPart(context: *anyopaque, gpa: Allocator, ledger: Id, wanted: Part) anyerror!replicas.Replica {
    const self: *FinanceLedger = @ptrCast(@alignCast(context));
    const guard = &self.directory.guard;
    guard.lockUncancelable(self.directory.io);
    defer guard.unlock(self.directory.io);
    const conn = try self.directory.connection();
    return partOf(conn, gpa, ledger, wanted) catch |err| if (conn.broken) error.Expired else err;
}

/// In one transaction, so that its selects see one instant: a change may be kept meanwhile on the other session.
fn partOf(conn: *persistence.Connection, gpa: Allocator, ledger: Id, wanted: Part) !replicas.Replica {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var text: [36]u8 = undefined;
    const reading = @import("infrastructure/persistence/finance_reading.zig");
    try conn.exec("begin isolation level repeatable read read only", &.{});
    errdefer conn.exec("rollback", &.{}) catch {};
    var replica = try reading.part(gpa, arena.allocator(), conn, .{ .ledger = ledger, .key = ids.text(ledger, &text), .part = wanted });
    errdefer replica.deinit();
    try conn.exec("commit", &.{});
    return replica;
}

pub fn read(self: *FinanceLedger, conn: *persistence.Connection, gpa: Allocator, ledger: Id) !replicas.Replica {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var text: [36]u8 = undefined;
    const key = ids.text(ledger, &text);
    // Of before the reading, and kept only once it went through: one that failed leaves in memory the ledger of the
    // claim of before, which must not be written.
    const claimed = if (self.directory.holder) |holder| holder.taken.load(.acquire) else self.claimed;
    const reading = @import("infrastructure/persistence/finance_reading.zig");
    var replica = try reading.read(gpa, arena.allocator(), conn, ledger, key);
    errdefer replica.deinit();

    const rows = @import("infrastructure/persistence/finance_rows.zig");
    const noted = self.of orelse self;
    noted.writable = rows.flagOf(try reading.first(arena.allocator(), conn, rows.writes, &.{key}));
    noted.claimed = claimed;
    return replica;
}

fn persist(context: *anyopaque, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) anyerror!void {
    const self: *FinanceLedger = @ptrCast(@alignCast(context));
    if (!self.writable) return error.Denied;
    const conn = try self.directory.connection();
    if (self.directory.holder) |holder| {
        if (!holder.confirm()) return error.Unclaimed;
        // The claim was lost and taken again since the ledger was read: another `dracma` may have written it.
        if (holder.taken.load(.acquire) != self.claimed) return error.Changed;
    }
    keep(conn, scratch, replica, payloads) catch |err| return if (conn.broken) error.Expired else err;

    const logger = @import("commons/logger.zig");
    logger.trace(module_name, "change kept ({d} events)", .{payloads.len});
}

/// One transaction.
fn keep(conn: *persistence.Connection, scratch: Allocator, replica: *const replicas.Replica, payloads: []const events.Payload) !void {
    var text: [36]u8 = undefined;
    try conn.exec("begin", &.{});
    changed(conn, scratch, replica, payloads, ids.text(replica.ledger.id, &text)) catch |err| {
        const code = conn.lastCode();
        conn.exec("rollback", &.{}) catch {};
        if (err == error.Postgres and std.mem.eql(u8, code, "42501")) return error.Denied;
        return err;
    };
    try conn.exec("commit", &.{});
}

/// The version first, as the server does: a client of the server that read the ledger before has to read it again, and
/// the row of the ledger is held before any other.
fn changed(
    conn: *persistence.Connection,
    scratch: Allocator,
    replica: *const replicas.Replica,
    payloads: []const events.Payload,
    key: []const u8,
) !void {
    const rows = @import("infrastructure/persistence/finance_rows.zig");
    try conn.exec(rows.advance, &.{key});

    const writing = @import("infrastructure/persistence/finance_writing.zig");
    try writing.write(scratch, conn, replica, payloads);
}
