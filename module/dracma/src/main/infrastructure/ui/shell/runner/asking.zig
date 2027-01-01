//! The functions of `shell/runner`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const copies = @import("infrastructure/ui/shell/copy.zig");

/// One question asked of a facade, and its answer. Without a runner it is answered at once; with one, `waiting` until
/// the answer lands, and then `take` gives it once. `call` makes the call, on the thread of the runner; what it
/// answers is copied into the arena of the question, with what was asked, so both outlive the frame. A password asked
/// with (a field `password` or `repeat`) is wiped when the question is over.
pub fn Ask(comptime Facade: type, comptime Args: type, comptime Result: type, comptime call: fn (Facade, Allocator, Args) Result) type {
    const types = @import("infrastructure/ui/shell/runner/types.zig");
    const Runner = types.Runner;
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
