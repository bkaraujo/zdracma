//! The types of `concurrency/object_pool`. The functions are in the other files of the directory; a type names the ones
//! that are its methods. Only what depends on the `T` of a generic type is written here.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stacks = @import("concurrency/object_pool/index_stack.zig");
const object_pools = @import("concurrency/object_pool/object_pool.zig");
const settings_functions = @import("concurrency/object_pool/settings.zig");
const reactors = @import("concurrency/reactor/types.zig");

/// What the variables of the pools start with; the name of the pool, if any, and the field follow.
pub const settings_prefix = "DRACMA_POOL_";

/// The fields of `PoolSettings` that can be set by name; in upper case, the end of their variables.
pub const setting_names = .{
    "min_idle",            "max_size",         "acquire_timeout_ms",      "idle_timeout_ms", "max_lifetime_ms",
    "validate_on_acquire", "lease_timeout_ms", "maintenance_interval_ms",
};

/// The limits of an `ObjectPool`, with their defaults; the times are in milliseconds.
pub const PoolSettings = extern struct {
    /// Objects `maintain` keeps ready while the pool is idle.
    min_idle: u32 = 0,
    /// Objects alive at once, lent or idle.
    max_size: u32 = 10,
    /// How long `acquire` waits for a free object.
    acquire_timeout_ms: u32 = 30_000,
    /// An object idle for longer than this is closed instead of lent, unless it is one of the `min_idle` kept open.
    idle_timeout_ms: u32 = 600_000,
    /// An object older than this is closed instead of lent.
    max_lifetime_ms: u32 = 1_800_000,
    /// Ask the factory whether an idle object still works before lending it.
    validate_on_acquire: bool = true,
    /// An object lent for longer than this is reported.
    lease_timeout_ms: u32 = 60_000,
    /// How often the pool is looked after (`maintain` and `checkLeases`).
    maintenance_interval_ms: u32 = 1000,

    pub const normalized = settings_functions.normalized;
    pub const set = settings_functions.set;
    pub const fromEnvironment = settings_functions.fromEnvironment;
    pub const overridden = settings_functions.overridden;
};

/// Why no object was lent: none came back within `acquire_timeout_ms`, the pool closed, or the factory made none.
pub const PoolError = error{ Timeout, Closed, CreateFailed };

/// A fiber waiting for a slot: the reactor slot it holds.
pub const Sleeper = struct { reactor: *reactors.Reactor, ticket: reactors.Ticket };

/// How an `ObjectPool` makes, checks and closes its objects.
pub fn Factory(comptime T: type) type {
    return struct {
        context: *anyopaque,
        /// A new object, or null when it cannot be made.
        create: *const fn (context: *anyopaque) ?*T,
        destroy: *const fn (context: *anyopaque, object: *T) void,
        /// Whether an idle object still works.
        valid: *const fn (context: *anyopaque, object: *T) bool,
        /// Whether an object given back may be kept, as far as what it knows of itself: called at each `release`, so it
        /// must not wait. One that may not is closed, whatever `validate_on_acquire` says.
        sound: *const fn (context: *anyopaque, object: *T) bool = always,
        /// Whether the last object could not be made for want of room where they are made (the server takes no more
        /// connections), and not because it cannot be reached: `acquire` then waits for one that is lent.
        crowded: *const fn (context: *anyopaque) bool = object_pools.never,
        /// What the objects are called in the log.
        noun: []const u8 = "object",

        // coverage: off
        fn always(_: *anyopaque, _: *T) bool {
            return true;
        }
    };
}

/// Where a slot is and whether it has an object, which says who may touch it.
pub const State = enum(u8) {
    /// No object: on the free stack, or with who popped it.
    empty,
    /// Popped from the free stack, its object being made.
    making,
    /// On the idle stack, with its object.
    idle,
    /// Popped from the idle stack, by who looks whether its object still serves; or while `maintain` held it, which then
    /// puts the slot back.
    taken,
    lent,
    /// On the idle stack, but its object is with `maintain`.
    held,
    /// On the idle stack without an object: `maintain` closed it.
    hollow,
};

/// Why an object is closed, as the log says it.
pub const Reason = enum { idle, expired, discarded, unusable };

/// The slots found idle and lent; the ones in passing between states are in neither.
pub const Counts = struct { idle: u32 = 0, lent: u32 = 0 };

/// A lock-free stack of slot indices: the head keeps the index + 1 (0 is empty) and, above it, a tag that each change
/// moves on. Sequentially consistent, so a push followed by a look at `closed` pairs with `close` (see `release`).
pub const IndexStack = struct {
    head: std.atomic.Value(u64) = .init(0),

    pub const push = stacks.push;
    pub const pop = stacks.pop;
};

/// Lends objects that are costly to make and keeps them for the next borrower (`object_pool.zig`). Must not move once
/// shared, and every lease must be back before `deinit`.
pub fn ObjectPool(comptime T: type) type {
    const Ring = @import("concurrency/ring/types.zig").Ring;
    return struct {
        const Self = @This();

        /// A lent object; give it back with `release` or `discard`.
        pub const Lease = struct { index: u32, object: *T };

        /// The place of one object, reused by the ones that come after it. The times are of `clock`, in nanoseconds.
        pub const Slot = struct {
            object: *T = undefined,
            /// Read by `maintain` to find what to close, and again once it holds the slot.
            created_ns: std.atomic.Value(i64) = .init(0),
            idle_since_ns: std.atomic.Value(i64) = .init(0),
            /// Read by `checkLeases` while the borrower holds it.
            lent_since_ns: std.atomic.Value(i64) = .init(0),
            reported: std.atomic.Value(bool) = .init(false),
            /// Read by `count` and `checkLeases`, swapped by `popIdle`, `hold` and `settle`; the rest belongs to whoever has
            /// the slot.
            state: std.atomic.Value(State) = .init(.empty),
        };

        /// How the pool is now, for a screen that watches it; a snapshot, not exact while others borrow and give back.
        pub const Stats = struct {
            max: u32,
            idle: u32,
            lent: u32,
            /// Borrowers waiting for an object.
            waiting: u32,
            /// `acquire` calls that gave up waiting, since the pool began.
            timeouts: u32,
            /// Objects lent for longer than `lease_timeout_ms`.
            stuck: u32,
        };

        gpa: Allocator,
        io: std.Io,
        name: []const u8,
        factory: Factory(T),
        settings: PoolSettings,
        slots: []Slot,
        links: []std.atomic.Value(u32),
        idle: IndexStack = .{},
        free: IndexStack = .{},
        idle_count: std.atomic.Value(u32) = .init(0),
        epoch: std.atomic.Value(u32) = .init(0),
        waiters: std.atomic.Value(u32) = .init(0),
        /// `acquire` calls that gave up waiting, since the pool began.
        timeouts: std.atomic.Value(u32) = .init(0),
        closed: std.atomic.Value(bool) = .init(false),
        /// Keeps a second caller out of `maintain`.
        maintaining: std.atomic.Value(bool) = .init(false),
        /// The fibers waiting for a slot, oldest first; some may have stopped waiting.
        sleepers: Ring(Sleeper),

        pub fn init(gpa: Allocator, io: std.Io, name: []const u8, factory: Factory(T), wanted: PoolSettings) Allocator.Error!Self {
            var self: Self = .{
                .gpa = gpa,
                .io = io,
                .name = name,
                .factory = factory,
                .settings = wanted.normalized(),
                .slots = &.{},
                .links = &.{},
                .sleepers = undefined,
            };
            try object_pools.open(&self);
            return self;
        }

        /// `maintain` and `checkLeases`, as the job of a `Periodic`: `.{ .context = &pool, .run = Pool.lookAfter }`.
        pub fn lookAfter(context: *anyopaque) void {
            const self: *Self = @ptrCast(@alignCast(context));
            self.maintain();
            _ = self.checkLeases();
        }

        pub const deinit = object_pools.deinit;
        pub const close = object_pools.close;
        pub const acquire = object_pools.acquire;
        pub const tryAcquire = object_pools.tryAcquire;
        pub const release = object_pools.release;
        pub const discard = object_pools.discard;
        pub const maintain = object_pools.maintain;
        pub const checkLeases = object_pools.checkLeases;
        pub const idleCount = object_pools.idleCount;
        pub const size = object_pools.size;
        pub const stats = object_pools.stats;
    };
}
