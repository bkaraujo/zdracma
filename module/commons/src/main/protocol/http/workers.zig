//! The worker pool of the server: the accept thread `push`es connections, worker threads take and serve them.
//!
//! It grows as connections arrive, keeping `min_idle` workers free, up to `max_size`; a worker idle for
//! `idle_timeout_ms` beyond `min_idle` ends its thread.
const module_name: []const u8 = "protocol.http";

const std = @import("std");
const logger = @import("logger.zig");

const Allocator = std.mem.Allocator;
const net = std.Io.net;

pub const Limits = struct {
    min_idle: u16 = 2,
    max_size: u16 = 8,
    /// Accepted connections waiting for a worker; when full, `push` waits.
    queue_size: u16 = 64,
    /// 0 keeps every worker.
    idle_timeout_ms: u32 = 60_000,

    fn normalized(self: Limits) Limits {
        var out = self;
        out.max_size = @max(self.max_size, 1);
        out.min_idle = @min(self.min_idle, out.max_size);
        out.queue_size = @max(self.queue_size, 1);
        return out;
    }
};

/// What a worker does with a connection; the pool closes it afterwards.
pub const Job = struct {
    context: *anyopaque,
    serve: *const fn (context: *anyopaque, stream: net.Stream) void,
};

const Slot = struct {
    thread: ?std.Thread = null,
    running: bool = false,
    /// The connection being served, for `halt` to hang up.
    stream: ?net.Stream = null,
};

/// Must not move once `prestart` or `push` was called.
pub const Workers = struct {
    gpa: Allocator,
    io: std.Io,
    job: Job,
    limits: Limits,
    queued: std.ArrayList(net.Stream),
    slots: []Slot,
    mutex: std.Io.Mutex = .init,
    ready: std.Io.Condition = .init,
    space: std.Io.Condition = .init,
    total: u16 = 0,
    idle: u16 = 0,
    halted: bool = false,

    pub fn init(gpa: Allocator, io: std.Io, job: Job, requested: Limits) Allocator.Error!Workers {
        const limits = requested.normalized();
        var queued = try std.ArrayList(net.Stream).initCapacity(gpa, limits.queue_size);
        errdefer queued.deinit(gpa);
        const slots = try gpa.alloc(Slot, limits.max_size);
        @memset(slots, .{});
        return .{ .gpa = gpa, .io = io, .job = job, .limits = limits, .queued = queued, .slots = slots };
    }

    /// Halts, joins the threads, closes the connections still queued and frees.
    pub fn deinit(self: *Workers) void {
        self.halt();
        for (self.slots) |slot| if (slot.thread) |thread| thread.join();
        for (self.queued.items) |stream| stream.close(self.io);
        self.queued.deinit(self.gpa);
        self.gpa.free(self.slots);
    }

    /// Starts the `min_idle` workers.
    pub fn prestart(self: *Workers) std.Thread.SpawnError!void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        try self.grow();
    }

    /// Hands a connection to the workers; false, and the stream stays yours, after `halt`.
    pub fn push(self: *Workers, stream: net.Stream) bool {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        while (self.queued.items.len == self.limits.queue_size and !self.halted) self.space.waitUncancelable(self.io, &self.mutex);
        if (self.halted) return false;
        self.queued.appendAssumeCapacity(stream);
        logger.trace(module_name, "push: {d} queued, {d} idle of {d} workers", .{ self.queued.items.len, self.idle, self.total });
        self.growOrWarn();
        self.ready.signal(self.io);
        return true;
    }

    /// Ends the workers and hangs up the connections being served.
    pub fn halt(self: *Workers) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.halted = true;
        for (self.slots) |slot| if (slot.stream) |stream| hangUp(self.io, stream);
        self.ready.broadcast(self.io);
        self.space.broadcast(self.io);
    }

    /// Worker threads alive.
    pub fn size(self: *Workers) usize {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.total;
    }

    /// Under the lock: a worker for each queued connection and `min_idle` to spare, within `max_size`.
    fn grow(self: *Workers) std.Thread.SpawnError!void {
        while (self.total < self.limits.max_size and self.idle < self.queued.items.len + self.limits.min_idle) try self.spawn();
    }

    /// The connection stays queued for the workers there are.
    // coverage: off
    fn growOrWarn(self: *Workers) void {
        self.grow() catch |err| logger.warn(module_name, "cannot start a worker: {t}", .{err});
    }

    fn spawn(self: *Workers) std.Thread.SpawnError!void {
        var index: usize = 0;
        while (self.slots[index].running) index += 1;
        const slot = &self.slots[index];
        // A retired worker: it let go of the lock for the last time, so this does not wait for us.
        if (slot.thread) |ended| ended.join();
        slot.thread = null;
        slot.thread = try std.Thread.spawn(.{}, work, .{ self, index });
        slot.running = true;
        self.total += 1;
        self.idle += 1;
        logger.trace(module_name, "worker {d} started ({d} total)", .{ index, self.total });
    }

    fn work(self: *Workers, index: usize) void {
        while (self.take(index)) |stream| {
            self.job.serve(self.job.context, stream);
            self.finish(index);
            stream.close(self.io);
        }
    }

    /// The next connection; null when the worker must end.
    fn take(self: *Workers, index: usize) ?net.Stream {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        while (!self.halted) {
            if (self.queued.items.len > 0) {
                const stream = self.queued.orderedRemove(0);
                self.slots[index].stream = stream;
                logger.trace(module_name, "worker {d} took a connection", .{index});
                self.idle -= 1;
                self.space.signal(self.io);
                return stream;
            }
            self.ready.waitTimeout(self.io, &self.mutex, self.patience()) catch if (self.surplus()) break;
        }
        self.slots[index].running = false;
        self.total -= 1;
        self.idle -= 1;
        logger.trace(module_name, "worker {d} ended ({d} total)", .{ index, self.total });
        return null;
    }

    fn patience(self: *const Workers) std.Io.Timeout {
        if (self.limits.idle_timeout_ms == 0) return .none;
        return .{ .duration = .{ .raw = .fromMilliseconds(self.limits.idle_timeout_ms), .clock = .awake } };
    }

    fn surplus(self: *const Workers) bool {
        return self.idle > self.queued.items.len + self.limits.min_idle;
    }

    fn finish(self: *Workers, index: usize) void {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        self.slots[index].stream = null;
        self.idle += 1;
    }
};

/// Fails only when the peer is already gone, which is what is wanted.
// coverage: off
fn hangUp(io: std.Io, stream: net.Stream) void {
    stream.shutdown(io, .both) catch {};
}
