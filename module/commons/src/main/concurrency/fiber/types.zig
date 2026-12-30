//! The types of `concurrency/fiber`. The functions are in `fiber.zig`; a type names the ones that are its methods.
const std = @import("std");
const builtin = @import("builtin");
const switching = std.Io.fiber;

const fibers = @import("concurrency/fiber/fiber.zig");
const reactors = @import("concurrency/reactor/types.zig");

/// Whether fibers run on this target: Linux, on an architecture `std.Io.fiber` switches.
pub const fibers_supported = builtin.os.tag == .linux and switching.supported;

/// How a fiber is made (`Fiber.init`).
pub const FiberOptions = struct {
    /// Stack of each fiber, in KiB, above its guard page; only the pages it touches take memory.
    stack_kb: u32 = 256,
};

/// The system gave no memory for the stack, or could not protect its guard page.
pub const FiberError = error{SystemResources};

/// What the fiber's code does: `body` runs on the fiber's stack; `finished` runs once it returned, on the thread that ran
/// the fiber, and may free it.
pub const FiberHooks = struct {
    body: *const fn (fiber: *Fiber) void,
    finished: *const fn (fiber: *Fiber) void,
};

/// The size of the guard page of a stack, and what the stack is aligned to.
pub const page = std.heap.page_size_min;

/// What the fiber asks of the thread it switches back to.
pub const Request = union(enum) {
    finish,
    park: reactors.Watch,
};

/// Where the first switch into a fiber lands: the top of its stack, holding the fiber.
pub const Start = struct { fiber: *Fiber };

/// A body and the stack it runs on, which `deinit` unmaps. Whoever makes it owns it and must not move it after `init`.
pub const Fiber = struct {
    reactor: *reactors.Reactor,
    hooks: FiberHooks,
    /// The whole mapping: the guard page at the bottom, the stack above it.
    stack: []align(page) u8,
    /// The fiber's registers while it is switched out.
    context: switching.Context,
    /// The registers of the thread that runs it, while it runs.
    caller: switching.Context = undefined,
    /// Its own task is the one that resumes it.
    wait: reactors.Wait = .{ .task = .{ .run = fibers.step } },
    request: Request = .finish,
    failure: ?reactors.ParkError = null,
    /// The slot `hold` took for the next `park`.
    held: ?reactors.Ticket = null,

    pub const init = fibers.init;
    pub const reset = fibers.reset;
    pub const deinit = fibers.deinit;
    pub const start = fibers.start;
    pub const run = fibers.run;
    pub const hold = fibers.hold;
    pub const park = fibers.park;
};
