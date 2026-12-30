//! Threads, waits and pools: work goes to the one `ThreadPool`, and what would wait for I/O or for time parks on the
//! `Reactor`, as a `Wait` or as a whole `Fiber`, so its thread goes on with other tasks. Over them, `Socket`, the jobs
//! of `Periodic`, the lending of an `ObjectPool` and the `Gate`; and the `Lock` of who has no `Io`. See
//! `concurrency/AGENTS.md` for how they are used.
//!
//! This file is the public API; the files of `concurrency/`, a directory for each structure, are private, and the build
//! refuses them to the rest of the code (`layer`).
const atomics = @import("concurrency/atomics.zig");
pub const lower = atomics.lower;
pub const nap = atomics.nap;
pub const swap = atomics.swap;
pub const swapStrong = atomics.swapStrong;
pub const waitAtMost = atomics.waitAtMost;
const fiber = @import("concurrency/fiber/fiber.zig");
pub const currentFiber = fiber.current;
pub const readable = fiber.readable;
pub const writable = fiber.writable;
const fibers = @import("concurrency/fiber/types.zig");
pub const Fiber = fibers.Fiber;
pub const FiberError = fibers.FiberError;
pub const FiberHooks = fibers.FiberHooks;
pub const FiberOptions = fibers.FiberOptions;
pub const fibers_supported = fibers.fibers_supported;
const gates = @import("concurrency/gate/types.zig");
pub const Gate = gates.Gate;
const locks = @import("concurrency/lock/types.zig");
pub const Lock = locks.Lock;
const pools = @import("concurrency/object_pool/types.zig");
pub const Factory = pools.Factory;
pub const ObjectPool = pools.ObjectPool;
pub const PoolError = pools.PoolError;
pub const PoolSettings = pools.PoolSettings;
const periodics = @import("concurrency/periodic/types.zig");
pub const Job = periodics.Job;
pub const Periodic = periodics.Periodic;
const reactors = @import("concurrency/reactor/types.zig");
pub const Interest = reactors.Interest;
pub const Outcome = reactors.Outcome;
pub const ParkError = reactors.ParkError;
pub const Reactor = reactors.Reactor;
pub const ReactorError = reactors.ReactorError;
pub const ReactorOptions = reactors.ReactorOptions;
pub const Ticket = reactors.Ticket;
pub const Wait = reactors.Wait;
pub const Watch = reactors.Watch;
const sockets = @import("concurrency/socket/types.zig");
pub const ConnectError = sockets.ConnectError;
pub const Socket = sockets.Socket;
pub const SocketFailure = sockets.SocketFailure;
const threads = @import("concurrency/thread_pool/types.zig");
pub const SubmitError = threads.SubmitError;
pub const Task = threads.Task;
pub const ThreadPool = threads.ThreadPool;
pub const ThreadPoolOptions = threads.ThreadPoolOptions;
pub const min_stack_kb = threads.min_stack_kb;
