const std = @import("std");
const desks = @import("support/desk.zig");
const fake = @import("support/fake.zig");
const uis = @import("ui/ui.zig");
const ids = @import("domain/id.zig");
const budgets = @import("app/screens/budget.zig");

const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const Desk = desks.Desk;

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const grid = screen.child("grid");
const values = grid.child("body").child("values");
const dialog = uis.Id.root.child("budget").child("card");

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

fn search(desk: *Desk, text: []const u8) !void {
    try desk.click(desks.bar.child("find").child("search"));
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
    try expect(!state(&desk).form.open);
}

test "a month of an account sets its value, for it alone or the months after" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try search(&desk, "Aluguel");
    try desk.click(values.at(1).at(0));
    try desk.click(values.at(0).at(2));
    const form = &state(&desk).form;
    try expect(form.open);
    try equal(@as(i64, 220000), form.cents);
    try desk.click(dialog.child("value"));
    try desk.key(.backspace);
    try desk.key(.enter);
    try expect(!form.open);
    try equal(@as(i64, 22000), plannedOf(&desk, "Aluguel", 3));
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 4));
    try desk.click(values.at(0).at(5));
    try desk.click(dialog.child("following"));
    try desk.check("budget_form", canvas.surface());
    try desk.click(dialog.child("value"));
    try desk.write("5");
    try desk.click(dialog.child("actions").child("save"));
    try equal(@as(i64, 2200005), plannedOf(&desk, "Aluguel", 6));
    try equal(@as(i64, 2200005), plannedOf(&desk, "Aluguel", 12));
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 5));
    state(&desk).scroll.left = 1 << 30;
    try desk.draw();
    try desk.draw();
    try desk.click(values.at(0).at(13));
    try expect(!state(&desk).form.open);
    try desk.click(values.at(0).at(11));
    try expect(desk.rect(dialog.child("following")).w == 0);
    form.cents = 0;
    try desk.click(dialog.child("actions").child("save"));
    try equal(@as(i64, 0), plannedOf(&desk, "Aluguel", 12));
}

test "the budget dialog says why it set nothing, and closes without saving" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.budget);
    try search(&desk, "Aluguel");
    try desk.click(values.at(0).at(0));
    const form = &state(&desk).form;
    form.cents = -500;
    try desk.click(dialog.child("actions").child("save"));
    try expect(form.open and form.said.len > 0);
    try desk.draw();
    try expect(desk.rect(dialog.child("said")).w > 0);
    try desk.click(dialog.child("actions").child("cancel"));
    try expect(!form.open);
    try desk.click(values.at(0).at(0));
    try desk.key(.escape);
    try expect(!form.open);
    try equal(@as(i64, 220000), plannedOf(&desk, "Aluguel", 1));
}

test "a screen still to be built says so" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.importing);
    try expect(desk.rect(screen.child("soon")).w > 0);
}
