//! The port `Backend` of the routes over memory, for the tests: the directory is `MemoryAccess`, each transaction is
//! counted as committed or rolled back, and Bruno owns Casa where Ana reads.
const std = @import("std");
const Allocator = std.mem.Allocator;

const access = @import("domain/access/access.zig");
const Id = @import("domain/shared/id.zig").Id;
const backends = @import("infrastructure/http/server/backend.zig");
const memory = @import("../../application/memory_access.zig");

pub const MemoryBackend = struct {
    store: memory.MemoryAccess = .{},
    commits: u32 = 0,
    rollbacks: u32 = 0,
    /// What `roleOf` answers, when set.
    role_fails: ?anyerror = null,
    /// A sign in that leaves no user on the transaction.
    anonymous: bool = false,

    pub fn backend(self: *MemoryBackend) backends.Backend {
        return .{ .context = self, .begin_fn = begin, .role_fn = role };
    }

    /// Transactions begun and not yet finished.
    pub fn open(self: *const MemoryBackend, begun: u32) u32 {
        return begun - self.commits - self.rollbacks;
    }

    fn of(context: *anyopaque) *MemoryBackend {
        return @ptrCast(@alignCast(context));
    }

    fn begin(context: *anyopaque, _: Allocator, _: ?access.Actor) anyerror!backends.Unit {
        const self = of(context);
        return .{ .directory = self.store.directory(), .context = self, .finish_fn = finish, .signed_fn = signed };
    }

    fn finish(context: *anyopaque, commit: bool) void {
        const self = of(context);
        if (commit) self.commits += 1 else self.rollbacks += 1;
    }

    fn signed(context: *anyopaque) ?Id {
        const self = of(context);
        return if (self.store.signed and !self.anonymous) memory.bruno else null;
    }

    fn role(context: *anyopaque, user: Id, ledger: Id) anyerror!?access.Role {
        const self = of(context);
        if (self.role_fails) |err| return err;
        if (!std.mem.eql(u8, &ledger, &memory.casa)) return null;
        if (std.mem.eql(u8, &user, &memory.bruno)) return .owner;
        if (std.mem.eql(u8, &user, &memory.ana)) return .reader;
        return null;
    }
};
