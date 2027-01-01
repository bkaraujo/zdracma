//! The types of `persistence/schema/startup`. The functions are in the other files of the directory; a type names the
//! ones that are its methods.
const std = @import("std");

const concurrency = @import("commons/concurrency.zig");
const persistence = @import("commons/persistence.zig");
const pg = persistence.postgresql;
const claim = @import("infrastructure/persistence/schema/claim.zig");
const startup = @import("infrastructure/persistence/schema/startup/startup.zig");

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
    connection: ?*persistence.Connection = null,
    /// 1 while someone uses `connection`.
    turn: std.atomic.Value(u32) = .init(0),
    held: std.atomic.Value(bool) = .init(false),
    /// Times the claim was taken: another number means that another `dracma` may have written in between.
    taken: std.atomic.Value(u32) = .init(0),

    pub const take = startup.take;
    pub const keepInitialAdmin = startup.keepInitialAdmin;
    pub const reloadPause = startup.reloadPause;
    pub const confirm = startup.confirm;
    pub const holding = startup.holding;
    pub const watch = startup.watch;
    pub const borrow = startup.borrow;
    pub const giveBack = startup.giveBack;
    pub const release = startup.release;
    pub const renew = startup.renew;
    pub const tryEnter = startup.tryEnter;
    pub const leave = startup.leave;
};

/// The watch of a claim in a mode that has no threads nor reactor of its own (the standalone): one of each, for it
/// alone. In place: it must not move between `start` and `stop`.
pub const Watch = struct {
    threads: concurrency.ThreadPool,
    reactor: concurrency.Reactor,
    periodic: concurrency.Periodic,

    pub const start = startup.start;
    pub const stop = startup.stop;
};
