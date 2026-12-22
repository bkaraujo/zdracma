//! The state of a tree table (`widgets/tree.zig`): which groups are closed.
const std = @import("std");
const expect = std.testing.expect;

test "the groups seeded close once until a reset; a search shows them all open; a flip opens or closes one" {
    const trees = @import("infrastructure/ui/widgets/tree.zig");
    var tree: trees.Tree(u32) = .init(std.testing.allocator);
    defer tree.deinit();
    try tree.seed(&.{ 1, 2 });
    try tree.seed(&.{3});
    try expect(tree.isClosed(1) and tree.isClosed(2) and !tree.isClosed(3));
    tree.searching = true;
    try expect(!tree.isClosed(1));
    tree.searching = false;
    try tree.flip(1);
    try expect(!tree.isClosed(1));
    try tree.flip(1);
    try expect(tree.isClosed(1));
    tree.reset();
    try expect(!tree.isClosed(1));
    try tree.seed(&.{3});
    try expect(tree.isClosed(3));
}
