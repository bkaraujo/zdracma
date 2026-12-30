//! `Fiber`: a body run on a stack of its own, so a wait for I/O or for time parks it on the `Reactor` and gives its
//! thread back to the `ThreadPool`; the reactor's task resumes it later, on whichever thread of the pool takes the task.
//!
//! A fiber runs (`run`, or `start` through the pool) until its body parks or returns; then the thread that ran it goes on
//! with what it was doing. The park is made by that thread, after the fiber has switched out, so the reactor never
//! resumes a fiber that is still running. A fiber may resume on another thread: its body keeps no `threadlocal` across a
//! wait. `readable` and `writable` park when called from a fiber and `poll` otherwise, so the same code runs in fibers
//! and in plain threads (standalone, migrations, tests). The switch is `std.Io.fiber`'s; Linux only.
const std = @import("std");
const builtin = @import("builtin");
const linux = std.os.linux;
const switching = std.Io.fiber;

const reactor_module = @import("concurrency/reactor.zig");
const Reactor = reactor_module.Reactor;
const thread_pool = @import("concurrency/thread_pool.zig");

/// Scope of the log lines of this file.
const module_name: []const u8 = "commons.concurrency";

/// Whether fibers run on this target: Linux, on an architecture `std.Io.fiber` switches.
pub const supported = builtin.os.tag == .linux and switching.supported;

pub const Outcome = reactor_module.Outcome;
pub const Interest = reactor_module.Interest;
pub const ParkError = reactor_module.ParkError;
pub const Ticket = reactor_module.Ticket;

/// How a fiber is made (`Fiber.init`).
pub const Options = struct {
    /// Stack of each fiber, in KiB, above its guard page; only the pages it touches take memory.
    stack_kb: u32 = 256,
};

/// The system gave no memory for the stack, or could not protect its guard page.
pub const InitError = error{SystemResources};

/// What the fiber's code does: `body` runs on the fiber's stack; `finished` runs once it returned, on the thread that ran
/// the fiber, and may free it.
pub const Hooks = struct {
    body: *const fn (fiber: *Fiber) void,
    finished: *const fn (fiber: *Fiber) void,
};

const page = std.heap.page_size_min;

/// The fiber running on this thread, if any.
threadlocal var running: ?*Fiber = null;

/// What the fiber asks of the thread it switches back to.
const Request = union(enum) {
    finish,
    park: reactor_module.Watch,
};

/// Where the first switch into a fiber lands: the top of its stack, holding the fiber.
const Start = struct { fiber: *Fiber };

/// A body and the stack it runs on, which `deinit` unmaps. Whoever makes it owns it and must not move it after `init`.
pub const Fiber = struct {
    reactor: *Reactor,
    hooks: Hooks,
    /// The whole mapping: the guard page at the bottom, the stack above it.
    stack: []align(page) u8,
    /// The fiber's registers while it is switched out.
    context: switching.Context,
    /// The registers of the thread that runs it, while it runs.
    caller: switching.Context = undefined,
    /// Its own task is the one that resumes it.
    wait: reactor_module.Wait = .{ .task = .{ .run = step } },
    request: Request = .finish,
    failure: ?ParkError = null,
    /// The slot `hold` took for the next `park`.
    held: ?Ticket = null,

    /// Maps the stack; the fiber must not move afterwards. Run it with `run` or `start`.
    pub fn init(self: *Fiber, reactor: *Reactor, hooks: Hooks, options: Options) InitError!void {
        const bytes = std.mem.alignForward(usize, @as(usize, @max(options.stack_kb, 16)) * 1024, page) + page;
        const stack = try mapStack(bytes);
        const top = @intFromPtr(stack.ptr) + stack.len - 16;
        const landing: *Start = @ptrFromInt(top);
        landing.* = .{ .fiber = self };
        self.* = .{ .reactor = reactor, .hooks = hooks, .stack = stack, .context = first(top) };
    }

    /// Makes a finished fiber ready to run its body again, on the same stack.
    pub fn reset(self: *Fiber) void {
        self.context = first(@intFromPtr(self.stack.ptr) + self.stack.len - 16);
        self.request = .finish;
        self.failure = null;
        self.held = null;
    }

    /// Unmaps the stack: the fiber finished, or never ran.
    pub fn deinit(self: *Fiber) void {
        _ = linux.munmap(self.stack.ptr, self.stack.len);
    }

    /// Runs the fiber on a thread of the pool.
    pub fn start(self: *Fiber) thread_pool.SubmitError!void {
        return self.reactor.pool.submit(&self.wait.task);
    }

    /// Runs the fiber on this thread until it parks or finishes. Only for a fiber that is not parked: a new one.
    pub fn run(self: *Fiber) void {
        while (true) {
            const outer = running;
            running = self;
            _ = switching.contextSwitch(&.{ .old = &self.caller, .new = &self.context });
            running = outer;
            switch (self.request) {
                .finish => return self.hooks.finished(self),
                .park => |watch| {
                    // Once parked the fiber is the reactor's: it may run, finish and be freed before `arm` returns.
                    const ticket = self.held orelse self.reactor.reserve() catch |err| {
                        self.failure = err;
                        continue;
                    };
                    self.held = null;
                    self.reactor.arm(ticket, &self.wait, watch) catch |err| {
                        self.failure = err;
                        continue;
                    };
                    return;
                },
            }
        }
    }

    /// From the fiber's own body: takes the reactor slot of its next `park` now and returns its ticket, so that a waker
    /// can end that park with `Reactor.cancelTicket` even before the fiber has parked. The next call must be `park`.
    pub fn hold(self: *Fiber) ParkError!Ticket {
        const ticket = try self.reactor.reserve();
        self.held = ticket;
        return ticket;
    }

    /// From the fiber's own body: parks it until `fd` (if any) is ready for `interest` or `timeout_ms` passes (0 is no
    /// limit). Its thread goes back to the pool meanwhile; the fiber may come back on another one.
    pub fn park(self: *Fiber, fd: ?linux.fd_t, interest: Interest, timeout_ms: u32) ParkError!Outcome {
        self.request = .{ .park = .{ .fd = fd, .interest = interest, .timeout_ms = timeout_ms } };
        self.failure = null;
        _ = switching.contextSwitch(&.{ .old = &self.context, .new = &self.caller });
        if (self.failure) |err| return err;
        return self.wait.outcome;
    }
};

/// The fiber running on this thread, if any. Never inlined: a caller that waits may come back on another thread, so the
/// thread's variable is looked up again at each call.
pub noinline fn current() ?*Fiber {
    return running;
}

/// Waits until `fd` can be read or `timeout_ms` passes (0 is no limit): parked in a fiber, `poll` outside one.
pub fn readable(fd: linux.fd_t, timeout_ms: u32) ParkError!Outcome {
    return ready(fd, .readable, timeout_ms);
}

/// Waits until `fd` can be written or `timeout_ms` passes (0 is no limit): parked in a fiber, `poll` outside one.
pub fn writable(fd: linux.fd_t, timeout_ms: u32) ParkError!Outcome {
    return ready(fd, .writable, timeout_ms);
}

fn ready(fd: linux.fd_t, interest: Interest, timeout_ms: u32) ParkError!Outcome {
    if (current()) |fiber| return fiber.park(fd, interest, timeout_ms);
    return poll(fd, interest, timeout_ms);
}

/// `.timeout` when the time ran out; `.ready` otherwise, also when interrupted (waits tolerate waking for nothing).
fn poll(fd: linux.fd_t, interest: Interest, timeout_ms: u32) Outcome {
    const events: i16 = if (interest == .readable) linux.POLL.IN else linux.POLL.OUT;
    var fds = [_]linux.pollfd{.{ .fd = fd, .events = events, .revents = 0 }};
    const limit: i32 = if (timeout_ms == 0) -1 else @intCast(@min(timeout_ms, std.math.maxInt(i32)));
    return if (linux.poll(&fds, 1, limit) == 0) .timeout else .ready;
}

fn step(task: *thread_pool.Task) void {
    const wait: *reactor_module.Wait = @fieldParentPtr("task", task);
    const fiber: *Fiber = @fieldParentPtr("wait", wait);
    fiber.run();
}

/// The registers of a fiber that has not run: its stack at `top`, which holds its `Start`, and `entry` next.
// coverage: off
fn first(top: usize) switching.Context {
    return switch (builtin.cpu.arch) {
        .aarch64, .riscv64 => .{ .sp = top, .fp = 0, .pc = @intFromPtr(&entry) },
        // As if called: the return address would sit just below.
        .x86_64 => .{ .rsp = top - 8, .rbp = 0, .rip = @intFromPtr(&entry) },
        else => |arch| @compileError("fibers are not implemented on " ++ @tagName(arch)),
    };
}

/// The first instruction of a fiber: calls `begin` with its `Start` (the switch message is already the second argument).
/// The return address it leaves is 0, so a stack trace taken in the fiber (the testing allocator takes one at each
/// free) ends at `begin` instead of walking into the stack of the thread that last ran it.
// coverage: off
fn entry() callconv(.naked) void {
    switch (builtin.cpu.arch) {
        .aarch64 => asm volatile (
            \\ mov x0, sp
            \\ mov x30, xzr
            \\ b %[begin]
            :
            : [begin] "X" (&begin),
        ),
        .riscv64 => asm volatile (
            \\ mv a0, sp
            \\ mv ra, zero
            \\ tail %[begin]@plt
            :
            : [begin] "X" (&begin),
        ),
        .x86_64 => asm volatile (
            \\ movq $0, (%%rsp)
            \\ leaq 8(%%rsp), %%rdi
            \\ jmp %[begin:P]
            :
            : [begin] "X" (&begin),
        ),
        else => |arch| @compileError("fibers are not implemented on " ++ @tagName(arch)),
    }
}

// unwraps: 1
fn begin(landing: *Start, contexts: *const switching.Switch) callconv(.withStackAlign(.c, 16)) noreturn {
    _ = contexts;
    const fiber = landing.fiber;
    fiber.hooks.body(fiber);
    fiber.request = .finish;
    _ = switching.contextSwitch(&.{ .old = &fiber.context, .new = &fiber.caller });
    unreachable;
}

/// `bytes` of fresh memory, its lowest page unreadable, so a stack that grows past its end faults instead of writing
/// over what lies below.
// coverage: off
fn mapStack(bytes: usize) InitError![]align(page) u8 {
    const flags: linux.MAP = .{ .TYPE = .PRIVATE, .ANONYMOUS = true, .NORESERVE = true };
    const address = linux.mmap(null, bytes, .{ .READ = true, .WRITE = true }, flags, -1, 0);

    const logger = @import("logger.zig");
    if (linux.errno(address) != .SUCCESS) {
        logger.warn(module_name, "fiber stack of {d} bytes could not be mapped", .{bytes});
        return error.SystemResources;
    }
    const memory: [*]align(page) u8 = @ptrFromInt(address);
    if (linux.errno(linux.mprotect(memory, page, .{})) != .SUCCESS) {
        _ = linux.munmap(memory, bytes);
        logger.warn(module_name, "fiber stack guard page could not be set", .{});
        return error.SystemResources;
    }
    return memory[0..bytes];
}
