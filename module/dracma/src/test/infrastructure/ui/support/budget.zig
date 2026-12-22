//! What the tests of the budget share: the ids of its screen and the cell being edited.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const desks = @import("desk.zig");
const Desk = desks.Desk;
const ids = @import("domain/shared/id.zig");
const budgets = @import("infrastructure/ui/screens/form/budget.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

pub const screen = desks.content.child("screen");
pub const values = screen.child("grid").child("body").child("values");
pub const toast = uis.Id.root.child("toasts").at(0);

pub fn state(desk: *Desk) *budgets.Budget {
    return &desk.application.screens.budget;
}

pub fn named(desk: *Desk, name: []const u8) ids.Id {
    for (desk.application.book.?.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}

/// What `name` plans for `month` of 2026.
pub fn plannedOf(desk: *Desk, name: []const u8, month: u8) i64 {
    const account = named(desk, name);
    for (desk.application.book.?.ledger().budgets.get(2026).items) |item| {
        if (item.month == month and ids.eql(item.account, account)) return item.amount.cents;
    }
    return 0;
}

/// The account and month of the cell being edited (none when no cell is).
pub fn editing(desk: *Desk) ?struct { ids.Id, usize, usize } {
    const edit = state(desk).editing orelse return null;
    return .{ edit.account, edit.cell.row, edit.cell.column };
}

pub fn at(desk: *Desk, name: []const u8, row: usize, column: usize) !void {
    const found = editing(desk) orelse return error.NotEditing;
    try expect(ids.eql(found[0], named(desk, name)));
    try equal(row, found[1]);
    try equal(column, found[2]);
}

pub fn search(desk: *Desk, text: []const u8) !void {
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write(text);
}
