//! Driven port: what measures a `dracma` for the screen Administração. The server measures its pool, threads, HTTP and
//! sessions; the standalone mode, the connection of the session and its claim on the database. Both measure the process
//! and the database. What cannot be measured is said in the sample (`health.Database.unmeasured`), not as an error;
//! an error is only for lack of memory.
const std = @import("std");
const Allocator = std.mem.Allocator;

const health = @import("application/admin.zig").health;

/// The probe as its adapter gives it: `context` is the adapter's and goes back to it in each call.
pub const HealthProbe = struct {
    context: *anyopaque,
    sample_fn: *const fn (*anyopaque, Allocator) Allocator.Error!health.Sample,

    /// What was measured now; its texts live in `scratch`.
    pub fn sample(self: HealthProbe, scratch: Allocator) Allocator.Error!health.Sample {
        return self.sample_fn(self.context, scratch);
    }
};
