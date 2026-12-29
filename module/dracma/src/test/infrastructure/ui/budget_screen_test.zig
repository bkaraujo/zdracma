//! The budget: the screen, and a month edited in its cell. The keys that move the cell are in `budget_moves_test.zig`,
//! a click out of it and the scroll in `budget_scroll_test.zig`, apart so the tests run in parallel: see
//! `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const budgets = @import("support/budget.zig");
const editing = budgets.editing;
const plannedOf = budgets.plannedOf;
const screen = budgets.screen;
const search = budgets.search;
const state = budgets.state;
const values = budgets.values;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

test "budget: previsto month by month, the groups adding up, and the result at the foot" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.check("budget", canvas.surface());
    try desk.unfold();
    try expect(desk.rect(screen.child("figures").child("realized")).w > 0);
    try desk.click(values.at(0).at(0));
    try expect(state(&desk).said.len > 0);
    try expect(editing(&desk) == null);
    try desk.draw();
    try expect(desk.rect(screen.child("said")).w > 0);
}

test "a month opens in its cell: the first digit replaces it, Enter saves and goes down" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try search(&desk, "Aluguel");
    try desk.click(values.at(1).at(0));
    try expect(editing(&desk) == null);
    try desk.click(values.at(0).at(2));
    try budgets.at(&desk, "Aluguel", 0, 2);
    try equal(@as(i64, 220000), state(&desk).editing.?.cell.cents);
    try expect(desk.rect(values.at(0).at(2).child("editor")).w > 0);
    try desk.write("15");
    try equal(@as(i64, 15), state(&desk).editing.?.cell.cents);
    try desk.key(.backspace);
    try desk.write("90");
    try equal(@as(i64, 190), state(&desk).editing.?.cell.cents);
    try desk.key(.enter);
    try equal(@as(i64, 190), plannedOf(&desk, "Aluguel", 3));
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 4));
    // Below Aluguel there is only the result: the editing ends.
    try expect(editing(&desk) == null);
    try expect(desk.rect(budgets.toast).w > 0);
}

test "Control+Enter repeats the figure in the months after it; Escape gives up" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try search(&desk, "Aluguel");
    try desk.click(values.at(0).at(5));
    try desk.check("budget_cell", canvas.surface());
    try desk.write("99999900");
    try desk.press(.enter, .{ .control = true });
    try expect(editing(&desk) == null);
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 5));
    try equal(@as(i64, 99999900), plannedOf(&desk, "Aluguel", 6));
    try equal(@as(i64, 99999900), plannedOf(&desk, "Aluguel", 12));
    try desk.click(values.at(0).at(0));
    try desk.write("9");
    try desk.key(.escape);
    try expect(editing(&desk) == null);
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 1));
    // Zero takes the month out of the plan.
    try desk.click(values.at(0).at(6));
    try desk.key(.delete);
    try desk.key(.up);
    try equal(@as(i64, 0), plannedOf(&desk, "Aluguel", 7));
}
