//! The type of `concurrency/gate`. The functions are in `gate.zig`; the type names the ones that are its methods.
const gates = @import("concurrency/gate/gate.zig");
const pools = @import("concurrency/object_pool/types.zig");

/// Lets at most `most` in at once (`init`): `enter` takes a pass and `leave` gives it back. Must not move once shared.
pub const Gate = struct {
    /// Objects with nothing in them, of which only the number matters.
    passes: pools.ObjectPool(void),

    pub const Error = pools.PoolError;
    pub const Pass = pools.ObjectPool(void).Lease;

    pub const init = gates.init;
    pub const deinit = gates.deinit;
    pub const enter = gates.enter;
    pub const leave = gates.leave;
};
