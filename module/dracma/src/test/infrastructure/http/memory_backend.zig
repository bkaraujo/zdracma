//! The port `Backend` of the routes over memory, for the tests: the directory is `MemoryAccess`, each transaction is
//! counted as committed or rolled back, and Bruno owns Casa where Ana reads. The ledger of Casa lives in memory with its
//! version: what `load` gives is a copy, which `keep` takes in while the version is still the one it was read at.
const std = @import("std");
const Allocator = std.mem.Allocator;

const memory = @import("../../application/memory_access.zig");
const shared = @import("application/ports/shared_ledger.zig");
const access = @import("domain/access/access.zig");
const events = @import("domain/replication/event.zig");
const replicas = @import("domain/replication/replica.zig");
const Id = @import("domain/shared/id.zig").Id;
const backends = @import("infrastructure/http/server/backend.zig");

pub const MemoryBackend = struct {
    store: memory.MemoryAccess = .{},
    commits: u32 = 0,
    rollbacks: u32 = 0,
    /// What `roleOf` answers, when set.
    role_fails: ?anyerror = null,
    /// A sign in that leaves no user on the transaction.
    anonymous: bool = false,
    /// The ledger of Casa as it is kept, made at the first `load`, and its version.
    kept: ?replicas.Replica = null,
    version: u64 = 0,
    /// How many times the ledger was read.
    loads: u32 = 0,
    /// Held over `kept` and `version`: the page asks for more than one screen at a time.
    guard: std.atomic.Mutex = .unlocked,
    /// What `load` and `keep` answer, when set.
    load_fails: ?anyerror = null,
    keep_fails: ?anyerror = null,
    /// What a commit answers, when set; the transaction is then rolled back on the way out.
    commit_fails: ?anyerror = null,
    /// What a rollback answers, when set.
    rollback_fails: ?anyerror = null,

    pub fn deinit(self: *MemoryBackend) void {
        if (self.kept) |*replica| replica.deinit();
    }

    pub fn backend(self: *MemoryBackend) backends.Backend {
        return .{ .context = self, .begin_fn = begin, .role_fn = role };
    }

    /// Transactions begun and not yet finished.
    pub fn open(self: *const MemoryBackend, begun: u32) u32 {
        return begun - self.commits - self.rollbacks;
    }

    fn lock(self: *MemoryBackend) void {
        while (!self.guard.tryLock()) std.atomic.spinLoopHint();
    }

    fn of(context: *anyopaque) *MemoryBackend {
        return @ptrCast(@alignCast(context));
    }

    fn begin(context: *anyopaque, _: Allocator, _: ?access.Actor) anyerror!backends.Unit {
        const self = of(context);
        const ledger: shared.SharedLedger = .{ .context = self, .load_fn = load, .report_fn = loadReport, .keep_fn = keep };
        return .{ .directory = self.store.directory(), .ledger = ledger, .context = self, .finish_fn = finish, .signed_fn = signed };
    }

    fn finish(context: *anyopaque, commit: bool) anyerror!void {
        const self = of(context);
        if (if (commit) self.commit_fails else self.rollback_fails) |err| return err;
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

fn load(context: *anyopaque, gpa: Allocator, ledger: Id) anyerror!shared.Loaded {
    const self: *MemoryBackend = @ptrCast(@alignCast(context));
    if (self.load_fails) |err| return err;
    self.lock();
    defer self.guard.unlock();
    self.loads += 1;
    if (self.kept == null) self.kept = try replicas.Replica.init(std.testing.allocator, ledger, .{ @splat(11), @splat(12), @splat(13), @splat(14), @splat(15) });
    return .{ .replica = try copy(gpa, &self.kept.?), .version = self.version };
}

/// As the database answers it: the legs added up, and no transaction but those listed.
fn loadReport(context: *anyopaque, gpa: Allocator, id: Id, listed: ?shared.Listed) anyerror!shared.Loaded {
    var loaded = try load(context, gpa, id);
    errdefer loaded.replica.deinit();
    const arena = loaded.replica.arena.allocator();
    const ledger = &loaded.replica.ledger;
    const date = @import("domain/shared/date.zig");
    const periods = @import("domain/ledger/period.zig");
    var totals: std.ArrayList(@import("domain/ledger/ledger.zig").MonthTotal) = .empty;
    var out: std.ArrayList(Id) = .empty;
    for (ledger.transactions.all()) |transaction| {
        var kept = false;
        for (transaction.legs) |leg| {
            const day = transaction.effective(leg);
            const in = leg.direction == .incoming;
            try totals.append(arena, .{
                .account = leg.account,
                .month = date.monthOf(day),
                .realized = periods.isRealized(transaction, leg),
                .incoming = if (in) leg.amount else .zero,
                .outgoing = if (in) .zero else leg.amount,
            });
            if (listed) |asked| kept = kept or (day.year == asked.year and ledger.chart.within(leg.account, asked.account));
        }
        if (!kept) try out.append(arena, transaction.id);
    }
    for (out.items) |each| ledger.transactions.remove(each);
    ledger.totals = totals.items;
    return loaded;
}

fn keep(context: *anyopaque, _: Allocator, replica: *const replicas.Replica, _: []const events.Payload, version: u64) anyerror!u64 {
    const self: *MemoryBackend = @ptrCast(@alignCast(context));
    if (self.keep_fails) |err| return err;
    self.lock();
    defer self.guard.unlock();
    if (version != self.version) return error.Conflict;
    const fresh = try copy(std.testing.allocator, replica);
    self.kept.?.deinit();
    self.kept = fresh;
    self.version += 1;
    return self.version;
}

/// `replica` again, in `gpa`.
fn copy(gpa: Allocator, replica: *const replicas.Replica) !replicas.Replica {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const snapshot = @import("domain/replication/snapshot.zig");
    return snapshot.restore(gpa, replica.ledger.id, try snapshot.state(arena.allocator(), replica));
}
