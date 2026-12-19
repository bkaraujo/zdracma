//! The port `LedgerStore` over memory, for the tests: a ledger with only its five roots, read again on every `load`; what
//! `persist` answers is `fails`, and the reading fails with `unreadable`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ports/ledger_store.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const roots: [5]Id = .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) };

pub const MemoryLedgers = struct {
    fails: ?anyerror = null,
    unreadable: bool = false,
    /// How many changes were kept, and how many reads.
    kept: u32 = 0,
    loads: u32 = 0,

    pub fn store(self: *MemoryLedgers) stores.LedgerStore {
        return .{ .context = self, .load_fn = load, .persist_fn = persist };
    }

    fn load(context: *anyopaque, gpa: Allocator, id: Id) anyerror!replicas.Replica {
        const self: *MemoryLedgers = @ptrCast(@alignCast(context));
        if (self.unreadable) return error.NoDatabase;
        self.loads += 1;
        return replicas.Replica.init(gpa, id, roots);
    }

    fn persist(context: *anyopaque, _: Allocator, _: *const replicas.Replica, _: []const events.Payload) anyerror!void {
        const self: *MemoryLedgers = @ptrCast(@alignCast(context));
        if (self.fails) |err| return err;
        self.kept += 1;
    }
};
