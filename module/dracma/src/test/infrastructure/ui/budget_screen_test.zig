const std = @import("std");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;

const budgets = @import("infrastructure/ui/screens/form/budget.zig");
const ids = @import("domain/shared/id.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const values = screen.child("grid").child("body").child("values");
const toast = uis.Id.root.child("toasts").at(0);

fn state(desk: *Desk) *budgets.Budget {
    return &desk.application.screens.budget;
}

fn named(desk: *Desk, name: []const u8) ids.Id {
    for (desk.application.book.?.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}

/// What `name` plans for `month` of 2026.
fn plannedOf(desk: *Desk, name: []const u8, month: u8) i64 {
    const account = named(desk, name);
    for (desk.application.book.?.ledger().budgets.get(2026).items) |item| {
        if (item.month == month and ids.eql(item.account, account)) return item.amount.cents;
    }
    return 0;
}

/// The account and month of the cell being edited (none when no cell is).
fn editing(desk: *Desk) ?struct { ids.Id, usize, usize } {
    const edit = state(desk).editing orelse return null;
    return .{ edit.account, edit.cell.row, edit.cell.column };
}

fn at(desk: *Desk, name: []const u8, row: usize, column: usize) !void {
    const found = editing(desk) orelse return error.NotEditing;
    try expect(ids.eql(found[0], named(desk, name)));
    try equal(row, found[1]);
    try equal(column, found[2]);
}

fn search(desk: *Desk, text: []const u8) !void {
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write(text);
}

test "budget: previsto month by month, the groups adding up, and the result at the foot" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.check("budget", canvas.surface());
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
    try at(&desk, "Aluguel", 0, 2);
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
    try expect(desk.rect(toast).w > 0);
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

test "Tab and the arrows move the cell, past the groups, and end at the edges" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.click(values.at(2).at(0));
    try at(&desk, "Rendimentos", 2, 0);
    try desk.key(.tab);
    try at(&desk, "Rendimentos", 2, 1);
    try desk.press(.tab, .{ .shift = true });
    try at(&desk, "Rendimentos", 2, 0);
    try desk.key(.down);
    try at(&desk, "Salário", 3, 0);
    try desk.key(.down);
    try at(&desk, "Restaurantes", 6, 0);
    try desk.press(.enter, .{ .shift = true });
    try at(&desk, "Salário", 3, 0);
    try desk.key(.right);
    try desk.key(.left);
    try at(&desk, "Salário", 3, 0);
    // Alt with a key that the shell leaves alone only types.
    try desk.press(.enter, .{ .alt = true });
    try at(&desk, "Salário", 3, 0);
    try desk.key(.left);
    try expect(editing(&desk) == null);
    try desk.click(values.at(2).at(0));
    try desk.key(.up);
    try desk.key(.up);
    try expect(editing(&desk) == null);
}

test "a click elsewhere saves the cell, and a cell out of sight comes into view" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.click(values.at(3).at(0));
    try desk.write("7");
    try desk.click(values.at(6).at(1));
    try equal(@as(i64, 7), plannedOf(&desk, "Salário", 1));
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

test "a refused figure keeps the cell open with the reason; a new year or a hidden account closes it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try search(&desk, "Aluguel");
    try desk.click(values.at(0).at(0));
    state(&desk).editing.?.cell.cents = -500;
    try desk.key(.enter);
    try expect(state(&desk).said.len > 0);
    try at(&desk, "Aluguel", 0, 0);
    try desk.draw();
    try expect(desk.rect(screen.child("said")).w > 0);
    // Until it is fixed or given up, a click elsewhere leaves the cell where it is.
    try desk.click(values.at(0).at(1));
    try at(&desk, "Aluguel", 0, 0);
    try desk.key(.escape);
    try expect(state(&desk).said.len == 0);
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 1));

    try desk.click(values.at(0).at(0));
    state(&desk).editing.?.year = 2025;
    try desk.draw();
    try expect(editing(&desk) == null);
    try desk.click(values.at(0).at(0));
    state(&desk).editing.?.account = @splat(0);
    try desk.draw();
    try expect(editing(&desk) == null);
}
