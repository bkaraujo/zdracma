//! The methods of `Postgres`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("application/access.zig");
const Id = @import("domain/shared.zig").id.Id;
const types = @import("infrastructure/http/server/backend/types.zig");
const Backend = types.Backend;
const Postgres = types.Postgres;
const Unit = types.Unit;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server.backend";

/// A gate for a server of `threads` threads: passwords take half of them at most, and the others go on answering.
// coverage: off
pub fn gateFor(gpa: Allocator, io: std.Io, threads: u32) Allocator.Error!Postgres.concurrency.Gate {
    return Postgres.concurrency.Gate.init(gpa, io, "passwords", @max(threads / 2, 1), Postgres.patience_ms);
}

pub fn backend(self: *Postgres) Backend {
    return .{ .context = self, .begin_fn = begin, .role_fn = role };
}

// Everything below needs a live server: it is tested in `test/database.zig`.

/// No connection yet: the directory takes one at its first statement (`acquire`), so a request holds one only from
/// then to its end, and never while it works out a password.
// coverage: off
fn begin(context: *anyopaque, arena: Allocator, actor: ?access.Actor) anyerror!Unit {
    const self: *Postgres = @ptrCast(@alignCast(context));
    const open = try arena.create(Postgres.Open);
    const directory: Postgres.Directory = .{ .gpa = self.gpa, .io = self.io, .link = undefined, .gate = self.gate, .roles = self.roles };
    open.* = .{ .owner = self, .directory = directory, .ledger = .{ .link = undefined } };
    open.directory.link = open.link();
    open.ledger.link = open.link();
    if (actor) |who| {
        open.directory.me = who.user;
        open.ledger.me = who.user;
        open.directory.ledger = who.ledger;
    }
    return .{
        .directory = open.directory.directory(),
        .ledger = open.ledger.port(),
        .context = open,
        .finish_fn = finish,
        .signed_fn = signed,
    };
}

/// The connection of the transaction, taken from the pool and opened the first time.
// coverage: off
pub fn acquire(context: *anyopaque) anyerror!*Postgres.persistence.Connection {
    const open: *Postgres.Open = @ptrCast(@alignCast(context));
    if (open.lease) |lease| return lease.object;
    const pool = open.owner.pool;
    const lease = try pool.acquire();
    lease.object.exec(Postgres.begin_statement, &.{}) catch |err| {
        pool.discard(lease);
        return err;
    };
    open.lease = lease;
    return lease.object;
}

/// Ends the transaction, which only read, and gives the connection back; a later statement takes another.
// coverage: off
pub fn release(context: *anyopaque) void {
    const open: *Postgres.Open = @ptrCast(@alignCast(context));
    const lease = open.lease orelse return;
    open.lease = null;
    rollBack(open.owner.pool, lease);
}

// coverage: off
pub fn finish(context: *anyopaque, commit: bool) anyerror!void {
    const open: *Postgres.Open = @ptrCast(@alignCast(context));
    const lease = open.lease orelse return;
    open.lease = null;
    const pool = open.owner.pool;
    if (!commit) return rollBack(pool, lease);

    const logger = @import("commons/logger.zig");
    // PostgreSQL answers the `commit` of a failed transaction with a rollback, and no error.
    if (lease.object.transaction == .failed) {
        logger.warn(module_name, "commit of a failed transaction refused", .{});
        rollBack(pool, lease);
        return error.TransactionFailed;
    }
    lease.object.exec("commit", &.{}) catch |err| {
        const code = lease.object.lastCode();
        logger.warn(module_name, "commit failed: {t} {s}", .{ err, code });
        const contested = err == error.Postgres and Postgres.rows.contested(code);
        pool.discard(lease);
        return if (contested) error.Conflict else err;
    };
    pool.release(lease);
}

// coverage: off
fn rollBack(pool: *Postgres.pg.Pool, lease: Postgres.pg.Pool.Lease) void {
    lease.object.exec("rollback", &.{}) catch return pool.discard(lease);
    pool.release(lease);
}

// coverage: off
fn signed(context: *anyopaque) ?Id {
    const open: *Postgres.Open = @ptrCast(@alignCast(context));
    return open.directory.me;
}

// coverage: off
fn role(context: *anyopaque, user: Id, ledger: Id) anyerror!?access.Role {
    const self: *Postgres = @ptrCast(@alignCast(context));
    const ids = @import("domain/shared.zig").id;
    const sql = @import("infrastructure/persistence.zig").server_access_directory.sql;

    const lease = try self.pool.acquire();
    errdefer self.pool.discard(lease);
    var in: [36]u8 = undefined;
    var who: [36]u8 = undefined;
    const found = found: {
        var answered = try lease.object.query(sql.role_of, &.{ ids.text(ledger, &in), ids.text(user, &who) });
        defer answered.finish();
        const row = try answered.next() orelse break :found null;
        break :found access.Role.ofCode(row.text(0));
    };
    self.pool.release(lease);
    return found;
}
