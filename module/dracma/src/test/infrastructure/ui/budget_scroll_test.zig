//! The budget: a click out of the cell being edited, and the grid scrolled to the cell. Apart from
//! `budget_screen_test.zig` so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

test "a click elsewhere saves the cell, and a cell out of sight comes into view" {
    const desks = @import("support/desk.zig");
    const Desk = desks.Desk;
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.unfold();

    const budgets = @import("support/budget.zig");
    const at = budgets.at;
    const editing = budgets.editing;
    const state = budgets.state;
    const values = budgets.values;
    try desk.click(values.at(3).at(0));
    try desk.write("7");
    try desk.click(values.at(6).at(1));
    try equal(@as(i64, 7), budgets.plannedOf(&desk, "Salário", 1));
    try at(&desk, "Restaurantes", 6, 1);
    try desk.key(.escape);
    state(&desk).scroll.left = 1 << 30;
    try desk.draw();
    try desk.draw();
    try desk.click(values.at(3).at(13));
    try expect(editing(&desk) == null);
    try desk.click(values.at(3).at(11));
    try desk.key(.tab);
    try expect(editing(&desk) == null);
    try desk.click(values.at(3).at(11));
    try desk.key(.escape);
    // Going back to January scrolls the grid to it.
    const scrolled = state(&desk).scroll.left;
    try desk.click(values.at(3).at(11));
    for (0..11) |_| try desk.key(.left);
    try at(&desk, "Salário", 3, 0);
    try expect(state(&desk).scroll.left < scrolled);
}
