//! The ledger as the facades keep it, copied into a `Ledger` the screens can read: of the chart, ids, names, types and
//! the inactive mark travel (the same in `standalone`, `server` and `client`); with `entries`, and only for the screen
//! that asks for them, the transactions and the month closed too. The screens read the copy, and every write goes
//! through a facade and asks for a new copy at the next frame, so what is on screen is what is kept.
const std = @import("std");
const Allocator = std.mem.Allocator;

const creation = @import("domain/ledger/create.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const reversals = @import("domain/ledger/reversal.zig");
const updates = @import("domain/ledger/update.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const facades = @import("infrastructure/ui/screens/facade/chart_facade.zig");
const entry_facades = @import("infrastructure/ui/screens/facade/entry_facade.zig");

const module_name: []const u8 = "dracma.infrastructure.ui.screens.facade";

pub const Mirror = struct {
    gpa: Allocator,
    facade: facades.ChartFacade,
    /// The transactions; without it the copy has none, and only the Plano de contas reads it.
    entries: ?entry_facades.EntryFacade = null,
    ledger: ?ledgers.Ledger = null,
    /// The copy holds the transactions: the screen of the chart does not ask for them, the Extrato does.
    with_transactions: bool = false,
    /// Listed again at the next frame.
    stale: bool = true,
    /// Why the last listing failed; the ledger is then the last good one, or none.
    failure: ?anyerror = null,
    /// Goes up with every copy listed, so that a screen knows when what it computed of the copy is old.
    version: u64 = 0,

    pub fn deinit(self: *Mirror) void {
        if (self.ledger) |*kept| kept.deinit();
    }

    /// Lists again if a write or the user asked, or if `transactions` are wanted and the copy has none; a failure is
    /// kept to be shown.
    pub fn sync(self: *Mirror, scratch: Allocator, transactions: bool) void {
        const missing = transactions and !self.with_transactions and self.entries != null;
        if (!self.stale and !missing) return;
        self.stale = false;
        self.failure = null;
        self.load(scratch, transactions) catch |err| {
            self.failure = err;
        };
    }

    pub fn reload(self: *Mirror) void {
        self.stale = true;
    }

    fn load(self: *Mirror, scratch: Allocator, transactions: bool) !void {
        const entries = try self.facade.list(scratch);

        const kind = @import("domain/ledger/kind.zig");
        var roots: [kind.roots.len]?Id = @splat(null);
        for (entries) |entry| {
            if (entry.parent != null) continue;
            const at = std.mem.indexOfScalar(kind.Type, &kind.roots, entry.type) orelse return error.BadRoots;
            roots[at] = entry.id;
        }
        var found: [kind.roots.len]Id = undefined;
        for (&found, roots) |*id, root| id.* = root orelse return error.BadRoots;

        var fresh: ledgers.Ledger = try .init(self.gpa, @splat(0), found);
        errdefer fresh.deinit();
        for (entries) |entry| {
            try fresh.chart.put(.{ .id = entry.id, .parent = entry.parent, .name = entry.name, .type = entry.type, .inactive = entry.inactive });
        }
        const listing = if (transactions) self.entries else null;

        const clock = @import("commons/clock.zig");
        if (listing) |facade| {
            const listed = try facade.list(scratch);
            const watch: clock.Stopwatch = .start();
            for (listed.transactions) |transaction| try fresh.transactions.put(transaction);
            watch.trace(module_name, "{d} transactions copied", .{listed.transactions.len});
            fresh.closed = listed.closed;
        }
        self.deinit();
        self.ledger = fresh;
        self.with_transactions = listing != null;
        self.version +%= 1;
    }

    // Each write answers the refusal of the rules; a storage that does not answer is a refusal too.

    pub fn create(self: *Mirror, scratch: Allocator, spec: facades.Spec) !?Refusal {
        return self.settled(self.facade.create(scratch, spec));
    }

    pub fn change(self: *Mirror, scratch: Allocator, spec: facades.Spec) !?Refusal {
        return self.settled(self.facade.change(scratch, spec));
    }

    pub fn freeze(self: *Mirror, id: Id, inactive: bool) !?Refusal {
        return self.settled(self.facade.freeze(id, inactive));
    }

    pub fn remove(self: *Mirror, scratch: Allocator, id: Id) !?Refusal {
        return self.settled(self.facade.remove(scratch, id));
    }

    pub fn createTransaction(self: *Mirror, scratch: Allocator, spec: creation.CreateSpec) !?Refusal {
        const facade = self.entries orelse return unavailable;
        return self.settled(facade.create(scratch, spec));
    }

    pub fn changeTransaction(self: *Mirror, scratch: Allocator, spec: updates.UpdateSpec) !?Refusal {
        const facade = self.entries orelse return unavailable;
        return self.settled(facade.change(scratch, spec));
    }

    pub fn reverseTransaction(self: *Mirror, scratch: Allocator, spec: reversals.ReverseSpec) !?Refusal {
        const facade = self.entries orelse return unavailable;
        return self.settled(facade.reverse(scratch, spec));
    }

    pub fn removeTransaction(self: *Mirror, id: Id) !?Refusal {
        const facade = self.entries orelse return unavailable;
        return self.settled(facade.remove(id));
    }

    fn settled(self: *Mirror, answer: anyerror!?Refusal) ?Refusal {
        self.stale = true;
        return answer catch unavailable;
    }
};

const unavailable = Refusal.rule("storage.unavailable");
