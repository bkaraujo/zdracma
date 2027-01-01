//! The budget: the keys that move the cell being edited, and a figure refused. Apart from `budget_screen_test.zig`
//! so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const budgets = @import("support/budget.zig");
const at = budgets.at;
const editing = budgets.editing;
const screen = budgets.screen;
const state = budgets.state;
const values = budgets.values;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

test "Tab and the arrows move the cell, past the groups, and end at the edges" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.unfold();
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

test "a refused figure keeps the cell open with the reason; a new year or a hidden account closes it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.unfold();
    try budgets.search(&desk, "Aluguel");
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
    try equal(@as(i64, 220000), budgets.plannedOf(&desk, "Aluguel", 1));

    try desk.click(values.at(0).at(0));
    state(&desk).editing.?.year = 2025;
    try desk.draw();
    try expect(editing(&desk) == null);
    try desk.click(values.at(0).at(0));
    state(&desk).editing.?.account = @splat(0);
    try desk.draw();
    try expect(editing(&desk) == null);
}

fn typed(desk: *Desk, text: []const u8) !void {
    const events = @import("infrastructure/ui/platform.zig").event;
    var value: events.Text = .{};
    value.len = @intCast(text.len);
    @memcpy(value.bytes[0..text.len], text);
    try desk.event(.{ .text = value });
}

test "what is typed between two frames goes where each key left the keyboard" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.unfold();
    try desk.click(values.at(6).at(0));
    try at(&desk, "Restaurantes", 6, 0);
    try typed(&desk, "25000");
    try desk.event(.{ .key = .{ .key = .right, .pressed = true } });
    try typed(&desk, "3007");
    try desk.event(.{ .key = .{ .key = .backspace, .pressed = true } });
    try typed(&desk, "00");
    try desk.event(.{ .key = .{ .key = .enter, .pressed = true } });
    try desk.draw();
    try equal(@as(i64, 25000), budgets.plannedOf(&desk, "Restaurantes", 1));
    try equal(@as(i64, 30000), budgets.plannedOf(&desk, "Restaurantes", 2));

    desk.application.shell.screen = .importing;
    try desk.draw();
    try desk.draw();
    const file = screen.child("file");
    try desk.click(file.child("chosen").child("path"));
    try typed(&desk, "fatura.pdf");
    try desk.event(.{ .key = .{ .key = .tab, .pressed = true } });
    // Escolher arquivo comes between the path and the password.
    try desk.event(.{ .key = .{ .key = .tab, .pressed = true } });
    try typed(&desk, "segredo");
    try desk.draw();
    const importing = &desk.application.screens.importing;
    try std.testing.expectEqualStrings("fatura.pdf", importing.path.slice());
    try std.testing.expectEqualStrings("segredo", importing.password.slice());
}

test "Alt and an arrow leave the year alone while a cell is edited" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try desk.unfold();
    const year = desk.application.shell.period.year;
    try desk.click(values.at(2).at(0));
    try desk.press(.right, .{ .alt = true });
    try equal(year, desk.application.shell.period.year);
    try expect(editing(&desk) != null);
    try desk.key(.escape);
    try desk.press(.right, .{ .alt = true });
    try equal(year + 1, desk.application.shell.period.year);
}
