const std = @import("std");
const expect = std.testing.expect;
const equal = std.testing.expectEqual;
const io = std.testing.io;

const actions = @import("infrastructure/ui/shell/actions.zig");
const conflicts = @import("infrastructure/ui/screens/form/conflicts.zig");
const ids = @import("domain/shared/id.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const rows = screen.child("held").child("rows").child("rows");
const foot = screen.child("foot");
const dialog = uis.Id.root.child("discard").child("card");

fn state(desk: *Desk) *conflicts.Conflicts {
    return &desk.application.screens.conflicts;
}

fn held(desk: *Desk) usize {
    return desk.application.book.?.replica.held.all().len;
}

fn idOf(desk: *Desk, name: []const u8) ids.Id {
    for (desk.application.book.?.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    unreachable;
}

/// A transaction of `cents` from `from` into `to`, written as if by another device.
fn written(desk: *Desk, name: []const u8, day: u8, from: ids.Id, to: ids.Id) !void {
    const scratch = desk.keep.allocator();
    const amount: @import("domain/shared/money.zig").Money = .of(12345);

    const model = @import("domain/ledger/transaction.zig");
    const legs = try scratch.dupe(model.Leg, &.{
        .{ .id = ids.random(io), .account = from, .direction = .outgoing, .amount = amount },
        .{ .id = ids.random(io), .account = to, .direction = .incoming, .amount = amount },
    });
    const transaction: model.Transaction = .{ .id = ids.random(io), .name = name, .date = .{ .year = 2026, .month = 10, .day = day }, .legs = legs };
    try desk.application.book.?.write(scratch, &.{.{ .transaction_written = transaction }});
}

/// The example with two transactions held: one in October, closed; one into an account that is gone.
fn conflicted(desk: *Desk) !void {
    try desk.example(.conflicts);
    try actions.close(&desk.application.book.?, desk.keep.allocator(), .{ .year = 2026, .month = 10 });
    try written(desk, "Mercado de outubro", 10, idOf(desk, "Nubank"), idOf(desk, "Supermercado"));
    try written(desk, "Conta que sumiu", 12, idOf(desk, "Nubank"), ids.random(io));
    try desk.draw();
}

test "conflicts: none, says so" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.conflicts);
    try expect(desk.rect(screen.child("none")).w > 0);
}

test "the transactions held, why, and a choice to write again or discard" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try conflicted(&desk);
    try equal(@as(usize, 2), held(&desk));
    try desk.click(rows.at(0));
    try desk.check("conflicts", canvas.surface());
    try desk.click(foot.child("retry"));
    try expect(state(&desk).said.len > 0);
    try actions.close(&desk.application.book.?, desk.keep.allocator(), null);
    try desk.click(foot.child("retry"));
    try equal(@as(usize, 1), held(&desk));
    try expect(desk.rect(foot).w == 0);
}

test "discarding asks first" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try conflicted(&desk);
    try desk.click(rows.at(1));
    try desk.click(foot.child("discard"));
    try desk.check("conflicts_discard", canvas.surface());
    try desk.click(dialog.child("actions").child("cancel"));
    try expect(desk.rect(dialog).w == 0);
    try desk.click(foot.child("discard"));
    try desk.key(.escape);
    try expect(!state(&desk).discard.open);
    try desk.click(foot.child("discard"));
    try desk.click(dialog.child("actions").child("confirm"));
    try equal(@as(usize, 1), held(&desk));
    try expect(state(&desk).chosen == null);
}

test "a conflict resolved elsewhere closes its dialog" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try conflicted(&desk);
    state(&desk).discard.open = true;
    try desk.draw();
    try expect(desk.rect(dialog).w == 0);
}
