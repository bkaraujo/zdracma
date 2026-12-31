//! The recalculation of the totals by month asked in Administração: runs it, says in the log how it ended and keeps the
//! last one while the process runs, for the screen to show. Only counts are kept and logged: no name, no value.
const std = @import("std");
const Allocator = std.mem.Allocator;

const totals = @import("application/admin.zig").totals;
const TotalsKeeper = @import("application/ports/totals_keeper.zig").TotalsKeeper;

/// Scope of the log lines of this file.
const module_name: []const u8 = "dracma.application.usecases";

/// The local time.
pub const Clock = struct {
    context: *const anyopaque,
    now_fn: *const fn (*const anyopaque) totals.Moment,
};

/// Runs the recalculation and remembers the last one that ended well; shared by the requests, so it must not be copied.
pub const Recounts = struct {
    keeper: TotalsKeeper,
    clock: Clock,
    /// Held over `last`, only for a copy: the server answers many requests at a time.
    guard: std.atomic.Mutex = .unlocked,
    /// Null while none ran since the process started.
    last: ?totals.Done = null,

    pub fn run(self: *Recounts, scratch: Allocator) !totals.Recount {
        const time = @import("commons/time.zig");
        const logger = @import("commons/logger.zig");
        const start = time.clock.millis();
        const found = try self.keeper.recount(scratch);
        const lasted = time.clock.millis() - start;
        if (found.fixed > 0) {
            logger.warn(module_name, "totals recalculated: {d} wrong sums corrected in {d} ledgers", .{ found.fixed, found.ledgers });
        } else logger.info(module_name, "totals recalculated: {d} ledgers, nothing to correct", .{found.ledgers});
        self.hold();
        defer self.guard.unlock();
        self.last = .{ .found = found, .at = self.clock.now_fn(self.clock.context), .lasted_ms = lasted };
        return found;
    }

    /// The last one, ready to show; null while none ran. Its texts live in `scratch`.
    pub fn shown(self: *Recounts, scratch: Allocator) !?totals.Shown {
        const last = last: {
            self.hold();
            defer self.guard.unlock();
            break :last self.last;
        };
        return try totals.shown(scratch, last orelse return null, self.clock.now_fn(self.clock.context));
    }

    fn hold(self: *Recounts) void {
        while (!self.guard.tryLock()) std.atomic.spinLoopHint();
    }
};
