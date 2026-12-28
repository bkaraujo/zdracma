const std = @import("std");
const equal = std.testing.expectEqualStrings;
const expect = std.testing.expect;

const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const rows = screen.child("plans").child("rows").child("rows");
const panel = uis.Id.root.child("drawer").child("panel");

test "the installments of the month: totals, the months ahead and each purchase; search and an empty month" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.installments);
    try desk.check("installments", canvas.surface());
    try expect(desk.rect(rows.at(3)).w > 0);
    try expect(desk.rect(screen.child("ahead").child("bars")).w > 0);
    try expect(desk.rect(screen.child("figures").child("cards")).w == 0);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("Notebook");
    try expect(desk.rect(rows.at(0)).w > 0 and desk.rect(rows.at(1)).w == 0);
    try desk.write("zzz");
    try expect(desk.rect(screen.child("none")).w > 0);
    desk.application.shell.period = .{ .year = 2030, .month = 1 };
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(screen.child("none")).w > 0);
}

test "a click on a purchase opens the drawer of its entry, and deleting it there closes it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.installments);
    const state = &desk.application.screens.installments;
    const screens = &desk.application.screens;
    try expect(screens.wake(.installments, 0) == null);
    try desk.click(rows.at(0).at(0));
    const shown = state.drawer.shown orelse return error.NotShown;
    try expect(screens.wake(.installments, desk.now) != null);
    try desk.draw();

    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    try desk.wait(drawers.coming + 40);
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(panel).w > 0);
    state.removal.ask(shown);
    try desk.draw();
    try desk.click(uis.Id.root.child("removal").child("card").child("actions").child("delete"));
    try expect(!state.removal.open());
    try expect(desk.application.book.?.ledger().transactions.find(shown) == null);
}

test "the plans are kept between frames, and computed again when the month or the ledger changes" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.installments);
    const computed = &desk.application.screens.installments.computed;
    const first = computed.month.plans;
    try expect(first.len > 0);
    try std.testing.expectEqual(computed.month.total.cents, computed.totals[0]);
    // A mark that a new computation would write over.
    computed.totals[0] = -1;
    try desk.draw();
    try std.testing.expectEqual(@as(i64, -1), computed.totals[0]);
    try std.testing.expectEqual(first.ptr, computed.month.plans.ptr);
    const next = computed.totals[1];
    desk.application.shell.period = .{ .year = 2027, .month = 1 };
    try desk.draw();
    try std.testing.expectEqual(next, computed.totals[0]);
    try equal("Jan/27", computed.labels[0]);
    const count = computed.month.plans.len;
    const removed = computed.month.plans[0].transaction.id;
    desk.application.screens.installments.removal.ask(removed);
    try desk.draw();
    try desk.click(uis.Id.root.child("removal").child("card").child("actions").child("delete"));
    try std.testing.expectEqual(count - 1, computed.month.plans.len);
    try std.testing.expectEqual(computed.month.total.cents, computed.totals[0]);
}

test "short month names" {
    const contexts = @import("infrastructure/ui/screens/context.zig");
    const text = try contexts.short(std.testing.allocator, .{ .year = 2027, .month = 3 });
    defer std.testing.allocator.free(text);
    try equal("Mar/27", text);
}
