//! Where the calls that wait on the network or the database run, off the thread that draws the window: one at a time,
//! in the order asked, so that they never run over one another. A job does its call in `work`, on the other thread, and
//! takes the answer to the app in `land`, on the thread of the window, when the app drains the runner. Without a pool
//! the jobs wait to be stepped by hand (`step`), as the tests do.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const thread_pool = @import("commons/concurrency/thread_pool.zig");
const copies = @import("infrastructure/ui/shell/copy.zig");

/// What wakes the loop of the window when a job ended.
pub const Wake = struct {
    context: *anyopaque,
    wake_fn: *const fn (context: *anyopaque) void,
};

/// What the runner knows of a job of any type: it is a field of the `Held` that `submit` makes, and is found by it.
const Job = struct {
    task: thread_pool.Task,
    runner: *Runner,
    next: ?*Job = null,
    work_fn: *const fn (job: *Job) void,
    /// Frees the job; with `land`, hands the answer to the app first.
    end_fn: *const fn (job: *Job, land: bool) void,
};

/// The queues of the app, each with a thread of its own, so that what waits in one never holds another: the changes, in
/// the order asked; the reads, on connections of their own; and the work of this device (a file being read). One that is
/// missing has its calls made as a change is.
pub const Queues = struct { write: ?*Runner = null, read: ?*Runner = null, local: ?*Runner = null };

/// Jobs in order, linked through themselves.
const Line = struct {
    first: ?*Job = null,
    last: ?*Job = null,

    fn add(self: *Line, job: *Job) void {
        job.next = null;
        if (self.last) |last| last.next = job else self.first = job;
        self.last = job;
    }

    fn take(self: *Line) ?*Job {
        const job = self.first orelse return null;
        self.first = job.next;
        if (self.first == null) self.last = null;
        return job;
    }
};

/// One queue of jobs and their answers. The jobs point to it, so it stays where it is while there is one.
pub const Runner = struct {
    gpa: Allocator,
    io: Io,
    /// One thread; null when the jobs are stepped by hand.
    pool: ?*thread_pool.ThreadPool = null,
    wake: ?Wake = null,
    mutex: Io.Mutex = .init,
    /// Waiting to be stepped, without a pool.
    queued: Line = .{},
    /// Worked, waiting to land.
    done: Line = .{},

    /// Hands `value` to the runner. `T` has `work(*T) void`, `land(*T) void` and `deinit(*T) void`.
    pub fn submit(self: *Runner, comptime T: type, value: T) !void {
        // The job with its value, in one allocation, freed by `end`.
        const Held = struct {
            job: Job,
            value: T,

            fn work(job: *Job) void {
                const held: *@This() = @fieldParentPtr("job", job);
                held.value.work();
            }

            fn end(job: *Job, land_it: bool) void {
                const held: *@This() = @fieldParentPtr("job", job);
                if (land_it) held.value.land();
                held.value.deinit();
                job.runner.gpa.destroy(held);
            }
        };
        const held = try self.gpa.create(Held);
        errdefer self.gpa.destroy(held);
        held.* = .{ .value = value, .job = .{ .task = .{ .run = run }, .runner = self, .work_fn = Held.work, .end_fn = Held.end } };
        const pool = self.pool orelse return self.queued.add(&held.job);
        try pool.submitWait(&held.job.task);
    }

    fn run(task: *thread_pool.Task) void {
        const job: *Job = @fieldParentPtr("task", task);
        job.runner.finish(job);
    }

    fn finish(self: *Runner, job: *Job) void {
        job.work_fn(job);
        self.mutex.lockUncancelable(self.io);
        self.done.add(job);
        self.mutex.unlock(self.io);
        if (self.wake) |wake| wake.wake_fn(wake.context);
    }

    /// Works the next job here, without a pool; false when none waits.
    pub fn step(self: *Runner) bool {
        const job = self.queued.take() orelse return false;
        self.finish(job);
        return true;
    }

    /// Hands the answers of the jobs that ended to the app, on its thread; true when there was one.
    pub fn drain(self: *Runner) bool {
        var landed = false;
        while (self.next()) |job| : (landed = true) job.end_fn(job, true);
        return landed;
    }

    fn next(self: *Runner) ?*Job {
        self.mutex.lockUncancelable(self.io);
        defer self.mutex.unlock(self.io);
        return self.done.take();
    }

    /// Lets the jobs already asked for be done (a change on its way is not cut), then drops their answers: the app is
    /// closing. The pool, where there is one, is closed by its owner before this.
    pub fn deinit(self: *Runner) void {
        while (self.step()) {}
        while (self.next()) |job| job.end_fn(job, false);
    }
};

/// One question asked of a facade, and its answer. Without a runner it is answered at once; with one, `waiting` until
/// the answer lands, and then `take` gives it once. `call` makes the call, on the thread of the runner; what it
/// answers is copied into the arena of the question, with what was asked, so both outlive the frame. A password asked
/// with (a field `password` or `repeat`) is wiped when the question is over.
pub fn Ask(comptime Facade: type, comptime Args: type, comptime Result: type, comptime call: fn (Facade, Allocator, Args) Result) type {
    return struct {
        const Self = @This();

        /// What was asked and what came of it, both in the arena of the question: valid until the next `ask` or `drop`.
        pub const Answer = struct { args: Args, result: Result };
        /// The answer could not be kept: there was no memory for it.
        pub const Failed = Allocator.Error;
        /// The last number given to a question of this kind: none repeats, even in one made again in the same place.
        var turns: std.atomic.Value(u32) = .init(0);

        gpa: Allocator,
        /// Which question this is: the answer of one dropped is not taken.
        turn: u32 = 0,
        waiting: bool = false,
        answer: ?Answer = null,
        /// Where `answer` lives.
        arena: ?std.heap.ArenaAllocator = null,

        /// The job of one question. Its answer is taken only while `turn` is still the one of `self`.
        const Question = struct {
            self: *Self,
            turn: u32,
            facade: Facade,
            args: Args,
            arena: std.heap.ArenaAllocator,
            result: ?Result = null,
            /// The arena went to `self` with the answer: `deinit` leaves it.
            moved: bool = false,

            pub fn work(question: *Question) void {
                const found = call(question.facade, question.arena.allocator(), question.args);
                question.result = copies.deep(question.arena.allocator(), found) catch null;
            }

            pub fn land(question: *Question) void {
                const self = question.self;
                if (question.turn != self.turn) return;
                self.waiting = false;
                const result = question.result orelse return;
                self.hold(question.arena, .{ .args = question.args, .result = result });
                question.moved = true;
            }

            pub fn deinit(question: *Question) void {
                wipe(question.args);
                if (!question.moved) question.arena.deinit();
            }
        };

        pub fn init(gpa: Allocator) Self {
            return .{ .gpa = gpa };
        }

        pub fn deinit(self: *Self) void {
            self.drop();
        }

        /// Forgets the question and its answer: whoever asked is gone.
        pub fn drop(self: *Self) void {
            self.turn = turns.fetchAdd(1, .monotonic) +% 1;
            self.waiting = false;
            self.answer = null;
            if (self.arena) |*arena| arena.deinit();
            self.arena = null;
        }

        fn hold(self: *Self, arena: std.heap.ArenaAllocator, answer: Answer) void {
            // Nothing held: `ask` dropped what was before.
            self.arena = arena;
            self.answer = answer;
        }

        /// Asks; nothing when a question is already on its way.
        pub fn ask(self: *Self, runner: ?*Runner, facade: Facade, args: Args) !void {
            if (self.waiting) return;
            self.drop();
            var arena = std.heap.ArenaAllocator.init(self.gpa);
            errdefer arena.deinit();
            const kept = try copies.deep(arena.allocator(), args);
            const found = runner orelse {
                defer wipe(kept);
                const result = try copies.deep(arena.allocator(), call(facade, arena.allocator(), kept));
                return self.hold(arena, .{ .args = kept, .result = result });
            };
            errdefer wipe(kept);
            try found.submit(Question, .{ .self = self, .turn = self.turn, .facade = facade, .args = kept, .arena = arena });
            self.waiting = true;
        }

        /// The answer, once.
        pub fn take(self: *Self) ?Answer {
            const answer = self.answer orelse return null;
            self.answer = null;
            return answer;
        }
    };
}

/// Zeroes what was asked with that must not stay in memory.
fn wipe(args: anytype) void {
    const Args = @TypeOf(args);
    switch (@typeInfo(Args)) {
        .@"struct" => |info| inline for (info.field_names) |name| {
            const secret = comptime (std.mem.eql(u8, name, "password") or std.mem.eql(u8, name, "repeat"));
            if (secret) std.crypto.secureZero(u8, @constCast(@field(args, name))) else wipe(@field(args, name));
        },
        .@"union" => switch (args) {
            inline else => |payload| wipe(payload),
        },
        else => {},
    }
}
