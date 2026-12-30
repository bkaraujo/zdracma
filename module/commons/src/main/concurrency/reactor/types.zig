//! The types of `concurrency/reactor`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const std = @import("std");
const Allocator = std.mem.Allocator;
const linux = std.os.linux;

const reactors = @import("concurrency/reactor/reactor.zig");
const Ring = @import("concurrency/ring/types.zig").Ring;
const threads = @import("concurrency/thread_pool/types.zig");

/// Why a wait ended: its descriptor is ready, its time ran out, or it was canceled (also by the reactor closing).
pub const Outcome = enum(u8) { ready, timeout, canceled };

/// What a wait on a descriptor waits for.
pub const Interest = enum(u8) { readable, writable };

/// What a wait waits for: `fd` (if any) ready for `interest`, or `timeout_ms` (0 is no limit).
pub const Watch = struct {
    fd: ?linux.fd_t = null,
    interest: Interest = .readable,
    timeout_ms: u32 = 0,
};

/// A slot and its generation, from `reserve`: the slot's index << 32 | the generation.
pub const Ticket = u64;

/// A parked task. `task` runs once the wait ends, with `outcome` saying why.
pub const Wait = struct {
    task: threads.Task,
    outcome: Outcome = .canceled,
    /// The slot and generation of the last `park`, for `cancel`.
    ticket: std.atomic.Value(u64) = .init(0),
};

/// The size of the reactor, fixed at `init`.
pub const ReactorOptions = struct {
    /// Waits parked at once.
    slots: u32 = 1024,
};

/// Why a wait was not parked; its task does not run.
pub const ParkError = error{
    /// The reactor is closing.
    Closed,
    /// Every slot is taken.
    Full,
    /// The descriptor cannot be watched (closed, or a regular file).
    Unwatchable,
};

/// No memory for the tables of the reactor, or the system gave no epoll set or eventfd.
pub const ReactorError = Allocator.Error || error{SystemResources};

/// The deadline of a wait with no time limit: later than any other.
pub const no_deadline: i64 = std.math.maxInt(i64);
/// The epoll data of the reactor's own wake-up descriptor; a wait's is its generation and slot, never all ones.
pub const wake_marker: u64 = std.math.maxInt(u64);

/// A place in the table of waits. Each `reserve` gives it a new generation, which tells its waits apart.
pub const Slot = struct {
    /// generation << 3 | phase.
    state: std.atomic.Value(u64) = .init(0),
    deadline_ns: std.atomic.Value(i64) = .init(no_deadline),
    /// Written by the parker before arming; read by whoever fires the slot.
    wait: *Wait = undefined,
};

/// `dropped`: reserved, then canceled before it was armed. `early`: its descriptor, already in the epoll set, was ready
/// before it was armed.
pub const Phase = enum(u3) { idle, armed, reserved, dropped, early };

/// The table of waits and the thread that watches them; the tasks run on `pool`. Must not move once started.
pub const Reactor = struct {
    gpa: Allocator,
    io: std.Io,
    pool: *threads.ThreadPool,
    epoll: linux.fd_t,
    /// An eventfd in the epoll set: written to wake the thread (an earlier deadline, a task to resubmit, closing).
    waker: linux.fd_t,
    slots: []Slot,
    free: Ring(u32),
    /// Tasks fired while the pool was full; the thread submits them again.
    postponed: Ring(*threads.Task),
    /// The task the thread could not resubmit yet, tried before the others.
    held: ?*threads.Task = null,
    /// The earliest deadline of the armed slots, or later (a fired slot leaves its deadline here).
    next_deadline: std.atomic.Value(i64) = .init(no_deadline),
    closed: std.atomic.Value(bool) = .init(false),
    thread: ?std.Thread = null,

    pub const init = reactors.init;
    pub const start = reactors.start;
    pub const deinit = reactors.deinit;
    pub const park = reactors.park;
    pub const parkOn = reactors.parkOn;
    pub const reserve = reactors.reserve;
    pub const arm = reactors.arm;
    pub const cancel = reactors.cancel;
    pub const cancelTicket = reactors.cancelTicket;
    pub const parked = reactors.parked;
};
