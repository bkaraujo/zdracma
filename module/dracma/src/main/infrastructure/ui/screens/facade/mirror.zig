//! The chart of accounts as the facade keeps it, copied into a `Chart` the screen can read: ids, names, types and the
//! inactive mark are what travel (the same in `standalone`, `server` and `client`). The screen reads the copy, and every
//! write goes through the facade and asks for a new copy at the next frame, so what is on screen is what is kept.
const std = @import("std");
const Allocator = std.mem.Allocator;

const charts = @import("domain/ledger/chart.zig");
const kind = @import("domain/ledger/kind.zig");
const Id = @import("domain/shared/id.zig").Id;
const Refusal = @import("domain/shared/refusal.zig").Refusal;
const facades = @import("infrastructure/ui/screens/facade/chart_facade.zig");

pub const Mirror = struct {
    gpa: Allocator,
    facade: facades.ChartFacade,
    chart: ?charts.Chart = null,
    /// Listed again at the next frame.
    stale: bool = true,
    /// Why the last listing failed; the chart is then the last good one, or none.
    failure: ?anyerror = null,

    pub fn deinit(self: *Mirror) void {
        if (self.chart) |*kept| kept.deinit();
    }

    /// Lists again if a write or the user asked; a failure is kept to be shown.
    pub fn sync(self: *Mirror, scratch: Allocator) void {
        if (!self.stale) return;
        self.stale = false;
        self.failure = null;
        self.load(scratch) catch |err| {
            self.failure = err;
        };
    }

    pub fn reload(self: *Mirror) void {
        self.stale = true;
    }

    fn load(self: *Mirror, scratch: Allocator) !void {
        const entries = try self.facade.list(scratch);
        var roots: [kind.roots.len]?Id = @splat(null);
        for (entries) |entry| {
            if (entry.parent != null) continue;
            const at = std.mem.indexOfScalar(kind.Type, &kind.roots, entry.type) orelse return error.BadRoots;
            roots[at] = entry.id;
        }
        var found: [kind.roots.len]Id = undefined;
        for (&found, roots) |*id, root| id.* = root orelse return error.BadRoots;

        var fresh: charts.Chart = try .init(self.gpa, found);
        errdefer fresh.deinit();
        for (entries) |entry| {
            try fresh.put(.{ .id = entry.id, .parent = entry.parent, .name = entry.name, .type = entry.type, .inactive = entry.inactive });
        }
        self.deinit();
        self.chart = fresh;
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

    fn settled(self: *Mirror, answer: anyerror!?Refusal) ?Refusal {
        self.stale = true;
        return answer catch Refusal.rule("storage.unavailable");
    }
};
