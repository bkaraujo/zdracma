//! What the routes ask of the storage, one transaction per request: `begin` gives the directory of access bound to the
//! actor of the request, which takes a connection of the shared pool and opens the transaction at its first statement;
//! `finish` commits or rolls back and gives the connection back; a commit that fails is an error, so no route answers that
//! it kept what the database did not. The transaction is `repeatable read`: every statement sees the same instant, so a
//! ledger read by many of them is whole, and writing over what someone else changed since is refused (`error.Conflict`).
//! `roleOf` is the one query of the guard. A port, so that the routes are tested over memory; `Postgres` is the one of
//! the server.
const std = @import("std");
const Allocator = std.mem.Allocator;

const AccessDirectory = @import("application/ports/access_directory.zig").AccessDirectory;
const SharedLedger = @import("application/ports/shared_ledger.zig").SharedLedger;
const access = @import("domain/access/access.zig");
const Id = @import("domain/shared/id.zig").Id;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.http.server";

/// One transaction: what the request reads and writes through `directory` and `ledger`.
pub const Unit = struct {
    directory: AccessDirectory,
    ledger: SharedLedger,
    context: *anyopaque,
    finish_fn: *const fn (*anyopaque, bool) anyerror!void,
    signed_fn: *const fn (*anyopaque) ?Id,

    /// Commits when `commit`, else rolls back; the connection goes back to the pool either way. An error means the commit
    /// was not confirmed: the request must not say it was kept.
    pub fn finish(self: Unit, commit: bool) !void {
        return self.finish_fn(self.context, commit);
    }

    /// Rolls back, for the way out of a request that failed; nothing to do once finished.
    pub fn abandon(self: Unit) void {
        self.finish_fn(self.context, false) catch {};
    }

    /// The id of who signed in on this unit (Entrar).
    pub fn signed(self: Unit) ?Id {
        return self.signed_fn(self.context);
    }
};

/// The port itself: what the guard and the routes hold. `context` is of the implementation and must outlive it.
pub const Backend = struct {
    context: *anyopaque,
    begin_fn: *const fn (*anyopaque, Allocator, ?access.Actor) anyerror!Unit,
    role_fn: *const fn (*anyopaque, Id, Id) anyerror!?access.Role,

    /// A transaction for the request, its state in `arena`.
    pub fn begin(self: Backend, arena: Allocator, actor: ?access.Actor) !Unit {
        return self.begin_fn(self.context, arena, actor);
    }

    /// The role of `user` in `ledger`; null when it is not in it.
    pub fn roleOf(self: Backend, user: Id, ledger: Id) !?access.Role {
        return self.role_fn(self.context, user, ledger);
    }
};

/// The backend of the server: the shared pool of PostgreSQL connections, logged in as the owner of the database.
pub const Postgres = struct {
    gpa: Allocator,
    io: std.Io,
    pool: *Pool,
    /// How many passwords are worked out at once (`gateFor`).
    gate: ?*concurrency.Gate = null,
    /// Where a user made by the standalone mode signs in the first time (`ServerAccessDirectory.roles`).
    roles: ?pg.Options = null,

    const concurrency = @import("commons/concurrency.zig");
    const pg_driver = @import("commons/persistence/pooling/pg_driver.zig");
    const pg = @import("commons/persistence/driver/postgresql.zig");
    const Directory = @import("infrastructure/persistence/server_access_directory.zig").ServerAccessDirectory;
    const rows = @import("infrastructure/persistence/access_rows.zig");
    pub const Pool = pg_driver.Pool;

    const begin_statement = "begin isolation level repeatable read";

    /// How long a password waits for its turn.
    const patience_ms = 10_000;

    /// A gate for a server of `threads` threads: passwords take half of them at most, and the others go on answering.
    // coverage: off
    pub fn gateFor(gpa: Allocator, io: std.Io, threads: u32) Allocator.Error!concurrency.Gate {
        return concurrency.Gate.init(gpa, io, "passwords", @max(threads / 2, 1), patience_ms);
    }

    /// The state of one request, the `context` of its `Unit`; it lives in the arena of the request.
    const Open = struct {
        owner: *Postgres,
        /// Taken at the first statement of the request; null until then and once given back.
        lease: ?Pool.Lease = null,
        directory: Directory,
        ledger: @import("infrastructure/persistence/server_ledger.zig").ServerLedger,

        fn link(self: *Open) @import("infrastructure/persistence/server_access_directory.zig").Link {
            return .{ .context = self, .acquire_fn = acquire, .release_fn = release };
        }
    };

    pub fn backend(self: *Postgres) Backend {
        return .{ .context = self, .begin_fn = begin, .role_fn = role };
    }

    // Everything below needs a live server: it is tested in `test/database.zig`.

    /// No connection yet: the directory takes one at its first statement (`acquire`), so a request holds one only from
    /// then to its end, and never while it works out a password.
    // coverage: off
    fn begin(context: *anyopaque, arena: Allocator, actor: ?access.Actor) anyerror!Unit {
        const self: *Postgres = @ptrCast(@alignCast(context));
        const open = try arena.create(Open);
        const directory: Directory = .{ .gpa = self.gpa, .io = self.io, .link = undefined, .gate = self.gate, .roles = self.roles };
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
    fn acquire(context: *anyopaque) anyerror!*pg.Connection {
        const open: *Open = @ptrCast(@alignCast(context));
        if (open.lease) |lease| return lease.object;
        const pool = open.owner.pool;
        const lease = try pool.acquire();
        lease.object.exec(begin_statement, &.{}) catch |err| {
            pool.discard(lease);
            return err;
        };
        open.lease = lease;
        return lease.object;
    }

    /// Ends the transaction, which only read, and gives the connection back; a later statement takes another.
    // coverage: off
    fn release(context: *anyopaque) void {
        const open: *Open = @ptrCast(@alignCast(context));
        const lease = open.lease orelse return;
        open.lease = null;
        rollBack(open.owner.pool, lease);
    }

    // coverage: off
    fn finish(context: *anyopaque, commit: bool) anyerror!void {
        const open: *Open = @ptrCast(@alignCast(context));
        const lease = open.lease orelse return;
        open.lease = null;
        const pool = open.owner.pool;
        if (!commit) return rollBack(pool, lease);

        const logger = @import("commons/logger.zig");
        // PostgreSQL answers the `commit` of a failed transaction with a rollback, and no error.
        if (lease.object.status == 'E') {
            logger.warn(module_name, "commit of a failed transaction refused", .{});
            rollBack(pool, lease);
            return error.TransactionFailed;
        }
        lease.object.exec("commit", &.{}) catch |err| {
            const code = lease.object.lastCode();
            logger.warn(module_name, "commit failed: {t} {s}", .{ err, code });
            const contested = err == error.Postgres and rows.contested(code);
            pool.discard(lease);
            return if (contested) error.Conflict else err;
        };
        pool.release(lease);
    }

    // coverage: off
    fn rollBack(pool: *Pool, lease: Pool.Lease) void {
        lease.object.exec("rollback", &.{}) catch return pool.discard(lease);
        pool.release(lease);
    }

    // coverage: off
    fn signed(context: *anyopaque) ?Id {
        const open: *Open = @ptrCast(@alignCast(context));
        return open.directory.me;
    }

    // coverage: off
    fn role(context: *anyopaque, user: Id, ledger: Id) anyerror!?access.Role {
        const self: *Postgres = @ptrCast(@alignCast(context));
        const ids = @import("domain/shared/id.zig");
        const sql = @import("infrastructure/persistence/server_access_directory.zig").sql;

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
};
