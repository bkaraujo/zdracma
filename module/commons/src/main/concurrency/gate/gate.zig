//! The functions of `Gate`: how many may do something costly (work out the hash of a password) at once. Who comes when it
//! is full waits as a borrower of an `ObjectPool` does, for it is one, of nothing: a fiber parks and leaves its thread to
//! other work, and gives up (`error.Timeout`) after `patience_ms`. Must not move once shared.
const std = @import("std");

const types = @import("concurrency/gate/types.zig");
const pools = @import("concurrency/object_pool/types.zig");

/// What every pass points to, since the pool lends pointers.
var nothing: void = {};

/// Makes and closes the passes, which takes nothing and never fails.
const factory: pools.Factory(void) = .{ .context = @ptrCast(&nothing), .create = create, .destroy = destroy, .valid = valid, .noun = "pass" };

pub fn init(gpa: std.mem.Allocator, io: std.Io, name: []const u8, most: u32, patience_ms: u32) std.mem.Allocator.Error!types.Gate {
    return .{ .passes = try pools.ObjectPool(void).init(gpa, io, name, factory, .{
        .max_size = most,
        .acquire_timeout_ms = patience_ms,
        .validate_on_acquire = false,
        .idle_timeout_ms = 0,
        .max_lifetime_ms = 0,
        .lease_timeout_ms = 0,
    }) };
}

/// Everyone must have left.
pub fn deinit(self: *types.Gate) void {
    self.passes.deinit();
}

/// Give the pass back with `leave`.
pub fn enter(self: *types.Gate) pools.PoolError!types.Gate.Pass {
    return self.passes.acquire();
}

pub fn leave(self: *types.Gate, pass: types.Gate.Pass) void {
    self.passes.release(pass);
}

fn create(_: *anyopaque) ?*void {
    return &nothing;
}

fn destroy(_: *anyopaque, _: *void) void {}

/// Never asked: the passes are not validated.
// coverage: off
fn valid(_: *anyopaque, _: *void) bool {
    return true;
}
