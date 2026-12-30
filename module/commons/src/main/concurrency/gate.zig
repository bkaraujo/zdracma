//! `Gate`: how many may do something costly (work out the hash of a password) at once. Who comes when it is full waits as
//! a borrower of an `ObjectPool` does, for it is one, of nothing: a fiber parks and leaves its thread to other work, and
//! gives up (`error.Timeout`) after `patience_ms`. Must not move once shared.
const std = @import("std");

const object_pool = @import("concurrency/object_pool.zig");

/// The passes: objects with nothing in them, of which only the number matters.
const Pool = object_pool.ObjectPool(void);

/// Lets at most `most` in at once (`init`): `enter` takes a pass and `leave` gives it back.
pub const Gate = struct {
    passes: Pool,

    pub const Error = object_pool.Error;
    pub const Pass = Pool.Lease;

    pub fn init(gpa: std.mem.Allocator, io: std.Io, name: []const u8, most: u32, patience_ms: u32) std.mem.Allocator.Error!Gate {
        return .{ .passes = try Pool.init(gpa, io, name, factory, .{
            .max_size = most,
            .acquire_timeout_ms = patience_ms,
            .validate_on_acquire = false,
            .idle_timeout_ms = 0,
            .max_lifetime_ms = 0,
            .lease_timeout_ms = 0,
        }) };
    }

    /// Everyone must have left.
    pub fn deinit(self: *Gate) void {
        self.passes.deinit();
    }

    /// Give the pass back with `leave`.
    pub fn enter(self: *Gate) Error!Pass {
        return self.passes.acquire();
    }

    pub fn leave(self: *Gate, pass: Pass) void {
        self.passes.release(pass);
    }
};

/// What every pass points to, since the pool lends pointers.
var nothing: void = {};

/// Makes and closes the passes, which takes nothing and never fails.
const factory: object_pool.Factory(void) = .{ .context = @ptrCast(&nothing), .create = create, .destroy = destroy, .valid = valid, .noun = "pass" };

fn create(_: *anyopaque) ?*void {
    return &nothing;
}

fn destroy(_: *anyopaque, _: *void) void {}

/// Never asked: the passes are not validated.
// coverage: off
fn valid(_: *anyopaque, _: *void) bool {
    return true;
}
