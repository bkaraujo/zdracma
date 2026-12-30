//! What a mode that uses the database does before anything else: opens the connection that claims it (`claim`), kept
//! open and watched while the mode runs, and on it brings the schemas up to date (`migrator`). The user of the configuration is the
//! owner of the database.
const std = @import("std");

const Periodic = @import("commons/concurrency/periodic.zig").Periodic;
const Reactor = @import("commons/concurrency/reactor.zig").Reactor;
const thread_pool = @import("commons/concurrency/thread_pool.zig");
const logger = @import("commons/logger.zig");
const pg = @import("commons/persistence/driver/postgresql.zig");
const claim = @import("infrastructure/persistence/schema/claim.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.infrastructure.persistence.schema";

/// The first minor of each major with the security fixes of November 2026, as `server_version_num` says it. A major above
/// these has them; one below is not served.
const oldest = [_]u32{ 150020, 160016, 170012, 180007 };

/// Whether a server of version `number` (`server_version_num`: 160016 is 16.16) may be used.
pub fn supported(number: u32) bool {
    for (oldest) |first| {
        if (number / 10_000 == first / 10_000) return number >= first;
    }
    return number > oldest[oldest.len - 1];
}

/// The connection that holds the claim: close it when the mode ends, which lets the claim go. It keeps to the limits of
/// `options`, but while a migration runs (`migrator`).
// coverage: off
pub fn prepare(gpa: std.mem.Allocator, io: std.Io, options: pg.Options, kind: claim.Kind) !*pg.Connection {
    logger.trace(module_name, "database preparing ({t})", .{kind});
    const connection = try pg.Connection.open(gpa, io, options);
    errdefer connection.close();
    try checkVersion(connection);
    try claim.take(connection, kind);

    const migrator = @import("infrastructure/persistence/schema/migrator.zig");
    _ = try migrator.migrate(gpa, connection);
    return connection;
}

/// `error.DatabaseTooOld` for a server without the security fixes `supported` asks for.
// coverage: off
fn checkVersion(connection: *pg.Connection) !void {
    var rows = try connection.query("select current_setting('server_version_num')", &.{});
    const row = try rows.next() orelse return error.Protocol;
    const number = try std.fmt.parseInt(u32, row.get(0) orelse "", 10);
    try rows.end();
    if (supported(number)) return;
    logger.@"error"(module_name, "PostgreSQL {d} is too old: 15.20, 16.16, 17.12, 18.7 or newer", .{number});
    return error.DatabaseTooOld;
}

/// How often the claim is looked at.
pub const watch_ms = 1_000;

/// The claim of a mode, held from when it is first taken to `release`: the standalone mode starts while another
/// `dracma` holds it, and takes it later (Tentar de novo). PostgreSQL lets the claim go when its connection falls, so
/// the connection is looked at every `watch_ms` (`watch`, a job of a `Periodic`) and the claim taken again; until it
/// is, `holding` is false and nobody writes. Must not move while watched.
pub const Holder = struct {
    gpa: std.mem.Allocator,
    io: std.Io,
    options: pg.Options,
    kind: claim.Kind,
    /// Only of who has the turn (`enter`).
    connection: ?*pg.Connection = null,
    /// 1 while someone uses `connection`.
    turn: std.atomic.Value(u32) = .init(0),
    held: std.atomic.Value(bool) = .init(false),
    /// Times the claim was taken: another number means that another `dracma` may have written in between.
    taken: std.atomic.Value(u32) = .init(0),

    // Everything below needs a live server: it is tested in `test/database.zig`.

    /// Asks the server for the claim, taking it, and migrating, when it is not held: false while another `dracma`
    /// holds it. Any other failure (no server, a migration refused) goes up.
    // coverage: off
    pub fn take(self: *Holder) !bool {
        self.enter();
        defer self.leave();
        self.renew() catch |err| switch (err) {
            error.DatabaseInUse => return false,
            else => return err,
        };
        return true;
    }

    /// The initial administrator as the configuration says it (`server_access_directory.keepInitialAdmin`), on the
    /// connection of the claim.
    // coverage: off
    pub fn keepInitialAdmin(self: *Holder, password: []const u8) !void {
        const directory = @import("infrastructure/persistence/server_access_directory.zig");
        self.enter();
        defer self.leave();
        const conn = self.connection orelse return error.DatabaseInUse;
        try directory.keepInitialAdmin(self.gpa, self.io, conn, password);
    }

    /// The pause between reloads an administrator kept (`server_access_directory.reloadPause`), on the connection of the
    /// claim; null when none did.
    // coverage: off
    pub fn reloadPause(self: *Holder) !?u32 {
        const directory = @import("infrastructure/persistence/server_access_directory.zig");
        self.enter();
        defer self.leave();
        return directory.reloadPause(self.connection orelse return error.DatabaseInUse);
    }

    /// `take` before a write: false, and nothing may be written, when the claim could not be had.
    // coverage: off
    pub fn confirm(self: *Holder) bool {
        return self.take() catch |err| {
            logger.warn(module_name, "claim not confirmed: {t}", .{err});
            return false;
        };
    }

    /// Whether the claim was there when last looked at.
    // coverage: off
    pub fn holding(self: *const Holder) bool {
        return self.held.load(.acquire);
    }

    /// The job of the `Periodic`. A claim never taken is left to who asks for it (`take`); a connection in use now is
    /// being looked at already.
    // coverage: off
    pub fn watch(context: *anyopaque) void {
        const self: *Holder = @ptrCast(@alignCast(context));
        if (self.taken.load(.acquire) == 0 or !self.tryEnter()) return;
        defer self.leave();
        self.renew() catch |err| logger.trace(module_name, "claim not taken again: {t}", .{err});
    }

    /// The connection of the claim, for a query; `giveBack` after, also when it is null (the claim is not held).
    // coverage: off
    pub fn borrow(self: *Holder) ?*pg.Connection {
        self.enter();
        return self.connection;
    }

    // coverage: off
    pub fn giveBack(self: *Holder) void {
        self.leave();
    }

    /// Once nothing watches it.
    // coverage: off
    pub fn release(self: *Holder) void {
        self.held.store(false, .release);
        const open = self.connection orelse return;
        open.close();
        self.connection = null;
        logger.debug(module_name, "claim released ({t})", .{self.kind});
    }

    /// The claim held for sure, or why not. With the turn.
    // coverage: off
    fn renew(self: *Holder) !void {
        if (self.connection) |open| {
            if (open.ping()) |_| return else |err| logger.warn(module_name, "claim lost, no more writes: {t}", .{err});
            self.release();
        }
        self.connection = try prepare(self.gpa, self.io, self.options, self.kind);
        if (self.taken.fetchAdd(1, .acq_rel) > 0) logger.info(module_name, "claim taken again", .{});
        self.held.store(true, .release);
    }

    // coverage: off
    fn tryEnter(self: *Holder) bool {
        const atomics = @import("commons/concurrency/atomics.zig");
        return atomics.swapStrong(u32, &self.turn, 0, 1, .acquire) == null;
    }

    // coverage: off
    fn enter(self: *Holder) void {
        while (!self.tryEnter()) self.io.futexWaitUncancelable(u32, &self.turn.raw, 1);
    }

    // coverage: off
    fn leave(self: *Holder) void {
        self.turn.store(0, .release);
        self.io.futexWake(u32, &self.turn.raw, 1);
    }
};

/// The watch of a claim in a mode that has no threads nor reactor of its own (the standalone): one of each, for it
/// alone. In place: it must not move between `start` and `stop`.
pub const Watch = struct {
    threads: thread_pool.ThreadPool,
    reactor: Reactor,
    periodic: Periodic,

    // coverage: off
    pub fn start(self: *Watch, holder: *Holder) !void {
        self.threads = try .init(holder.gpa, holder.io, .{ .size = 1, .queue = 16 });
        errdefer self.threads.deinit();
        try self.threads.start();
        self.reactor = try .init(holder.gpa, holder.io, &self.threads, .{ .slots = 4 });
        errdefer self.reactor.deinit();
        try self.reactor.start();
        self.periodic = .init(&self.reactor, holder.io, watch_ms, .{ .context = holder, .run = Holder.watch });
        try self.periodic.start();
    }

    // coverage: off
    pub fn stop(self: *Watch) void {
        self.periodic.stop();
        self.reactor.deinit();
        self.threads.deinit();
    }
};
