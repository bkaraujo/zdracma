//! The type of `concurrency/lock`. The functions are in `lock.zig`; the type names the ones that are its methods.
const std = @import("std");

const locks = @import("concurrency/lock/lock.zig");

/// A lock that asks its caller for neither libc nor an `Io`: it spins a little, then sleeps on a futex, so who waits (for a
/// line to reach the disk) takes no processor.
pub const Lock = struct {
    /// 0 free, 1 taken, 2 taken and maybe waited for.
    state: std.atomic.Value(u32) = .init(0),

    pub const acquire = locks.acquire;
    pub const release = locks.release;
};
