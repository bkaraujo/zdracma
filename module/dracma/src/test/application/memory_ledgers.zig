//! The port `LedgerStore` over memory, for the tests: a ledger with only its five roots, read again on every `load`; what
//! `persist` answers is `fails`, and the reading fails with `unreadable`. With `keeps`, `load` answers the ledger as the
//! last change kept left it (then `deinit` it).
const std = @import("std");
const Allocator = std.mem.Allocator;

const stores = @import("application/ports/ledger_store.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;

pub const roots: [5]Id = .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) };

pub const MemoryLedgers = struct {
    fails: ?anyerror = null,
    /// What `persist` answers after it kept the change: the answer that did not come.
    lost: ?anyerror = null,
    unreadable: ?anyerror = null,
    keeps: bool = false,
    saved: ?replicas.Replica = null,
    /// How many changes were kept, and how many reads.
    kept: u32 = 0,
    loads: u32 = 0,

    pub fn deinit(self: *MemoryLedgers) void {
        if (self.saved) |*saved| saved.deinit();
        self.saved = null;
    }

    pub fn store(self: *MemoryLedgers) stores.LedgerStore {
        return .{ .context = self, .load_fn = load, .persist_fn = persist };
    }

    fn load(context: *anyopaque, gpa: Allocator, id: Id) anyerror!replicas.Replica {
        const self: *MemoryLedgers = @ptrCast(@alignCast(context));
        if (self.unreadable) |err| return err;
        self.loads += 1;
        if (self.saved) |*saved| return copy(gpa, saved);
        return replicas.Replica.init(gpa, id, roots);
    }

    fn persist(context: *anyopaque, _: Allocator, replica: *const replicas.Replica, _: []const events.Payload) anyerror!void {
        const self: *MemoryLedgers = @ptrCast(@alignCast(context));
        if (self.fails) |err| return err;
        self.kept += 1;
        if (!self.keeps) return;
        const fresh = try copy(std.testing.allocator, replica);
        self.deinit();
        self.saved = fresh;
        if (self.lost) |err| return err;
    }

    fn copy(gpa: Allocator, replica: *const replicas.Replica) !replicas.Replica {
        var arena: std.heap.ArenaAllocator = .init(gpa);
        defer arena.deinit();
        const snapshot = @import("domain/replication/snapshot.zig");
        return snapshot.restore(gpa, replica.ledger.id, try snapshot.state(arena.allocator(), replica));
    }
};
