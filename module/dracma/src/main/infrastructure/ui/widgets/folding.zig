//! Which accounts of a report's grid (Patrimônio, Evolução, Orçamento) are closed, as in the Plano de contas: the groups
//! right under the roots start closed, a click on the name of a group opens and closes it, a search shows every row and
//! `reset` forgets what was opened, for when the screen is left.
const std = @import("std");

const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const grids = @import("infrastructure/ui/widgets/grid.zig");

/// The groups opened and closed in one grid, by the id of the account; the screen keeps it between frames.
pub const Folding = struct {
    gpa: std.mem.Allocator,
    /// The groups the person changed from how they start.
    flipped: std.AutoHashMapUnmanaged(Id, void) = .empty,

    pub fn init(gpa: std.mem.Allocator) Folding {
        return .{ .gpa = gpa };
    }

    pub fn deinit(self: *Folding) void {
        self.flipped.deinit(self.gpa);
    }

    /// Every group as it starts again.
    pub fn reset(self: *Folding) void {
        self.flipped.clearRetainingCapacity();
    }

    /// Opens a closed group, closes an open one; a row with no key is no group.
    pub fn flip(self: *Folding, row: ?Id) !void {
        const key = row orelse return;
        if (!self.flipped.remove(key)) try self.flipped.put(self.gpa, key, {});
    }

    /// Takes the rows under closed groups out of `rows` (in the tree's order), and their keys out of `keys` with them,
    /// (ids, or optional ids) and marks what each row left is. A row with no key is no group. While `searching` nothing closes.
    pub fn fold(self: *const Folding, rows: *std.ArrayList(grids.Row), keys: anytype, searching: bool) void {
        var shut: ?u8 = null;
        var kept: usize = 0;
        for (rows.items, keys.items, 0..) |found, key, index| {
            if (shut) |depth| if (found.depth > depth) continue;
            shut = null;
            var row = found;
            const under = !searching and index + 1 < rows.items.len and rows.items[index + 1].depth > row.depth;
            const group: ?Id = if (under) key else null;
            row.branch = .leaf;
            if (group) |id| {
                const closed = (row.depth == 1) != self.flipped.contains(id);
                row.branch = if (closed) .closed else .open;
                if (closed) shut = row.depth;
            }
            rows.items[kept] = row;
            keys.items[kept] = key;
            kept += 1;
        }
        rows.shrinkRetainingCapacity(kept);
        keys.shrinkRetainingCapacity(kept);
    }
};
