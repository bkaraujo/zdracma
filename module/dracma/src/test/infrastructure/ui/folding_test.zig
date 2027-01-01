//! The closed accounts of a report's grid (`widgets/folding.zig`).
const std = @import("std");
const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "the groups under the roots start closed; a flip opens or closes one; a search shows every row" {
    const ids = @import("domain/shared.zig").id;
    const foldings = @import("infrastructure/ui/widgets/folding.zig");
    const grids = @import("infrastructure/ui/widgets.zig").grid;
    const gpa = std.testing.allocator;
    var folding: foldings.Folding = .init(gpa);
    defer folding.deinit();
    // A root, a group under it, a group under that with its account, a last account, and the result (no key).
    const depths = [_]u8{ 0, 1, 2, 3, 1, 0 };
    var keys_of: [6]?ids.Id = @splat(null);
    for (keys_of[0..5], 1..) |*key, n| key.* = @splat(@intCast(n));

    const Case = struct {
        fn shown(under: *const foldings.Folding, depth: []const u8, keys: []const ?ids.Id, searching: bool) !usize {
            var rows: std.ArrayList(grids.Row) = .empty;
            defer rows.deinit(std.testing.allocator);
            var kept: std.ArrayList(?ids.Id) = .empty;
            defer kept.deinit(std.testing.allocator);
            for (depth) |each| try rows.append(std.testing.allocator, .{ .name = "", .depth = each, .cells = &.{} });
            try kept.appendSlice(std.testing.allocator, keys);
            under.fold(&rows, &kept, searching);
            try expectEqual(rows.items.len, kept.items.len);
            return rows.items.len;
        }
    };
    try expectEqual(4, try Case.shown(&folding, &depths, &keys_of, false));
    try folding.flip(keys_of[1].?);
    try expectEqual(6, try Case.shown(&folding, &depths, &keys_of, false));
    try folding.flip(keys_of[0].?);
    try expectEqual(2, try Case.shown(&folding, &depths, &keys_of, false));
    try expectEqual(6, try Case.shown(&folding, &depths, &keys_of, true));
    // The result has no key: nothing to flip.
    try folding.flip(null);
    folding.reset();
    try expect(try Case.shown(&folding, &depths, &keys_of, false) == 4);
}
