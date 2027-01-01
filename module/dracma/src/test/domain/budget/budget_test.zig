const std = @import("std");
const equal = std.testing.expectEqual;
const gpa = std.testing.allocator;

const fixture = @import("../fixture.zig");
const budgets = @import("domain/budget.zig");
const plans = @import("domain/ledger.zig").budgets;
const Item = plans.Item;
const money = @import("domain/shared.zig").money;

fn item(account: [16]u8, month: u8, amount: i64) Item {
    return .{ .account = account, .month = month, .amount = .of(amount) };
}

fn refuses(chart: *const @import("domain/ledger.zig").chart.Chart, year: u16, items: []const Item, key: []const u8) !void {
    try std.testing.expectEqualStrings(key, budgets.save(chart, &.{}, .{ .year = year, .items = items }).refused.key);
}

test "plans positive values once a month for accounts without subaccounts" {
    var chart = try fixture.chart(gpa);
    defer chart.deinit();
    const rent = item(fixture.rent, 5, 100);
    try refuses(&chart, 1899, &.{rent}, "budget.year.range");
    try refuses(&chart, 10000, &.{}, "budget.year.range");
    try refuses(&chart, 2027, &.{item(fixture.rent, 5, 0)}, "budget.item.not_positive");
    try refuses(&chart, 2027, &.{item(fixture.rent, 5, money.max_leg.cents + 1)}, "budget.item.too_large");
    try refuses(&chart, 2027, &.{ rent, rent }, "budget.item.repeated");
    for ([_][16]u8{ fixture.id(999), fixture.bank_a, fixture.housing }) |account| {
        try refuses(&chart, 2027, &.{item(account, 5, 1)}, "budget.item.account");
    }
    const saved = budgets.save(&chart, &.{}, .{ .year = 2027, .items = &.{ rent, item(fixture.salary, 5, 9), item(fixture.rent, 6, 1) } });
    try equal(@as(usize, 3), saved.done.items.len);
}

test "replaces the whole year" {
    var all: plans.Budgets = .init(gpa);
    defer all.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try equal(@as(usize, 0), all.get(2027).items.len);
    try all.put(.{ .year = 2027, .items = &.{item(fixture.rent, 1, 500)} });
    try all.put(.{ .year = 2026, .items = &.{} });
    try all.put(.{ .year = 2027, .items = &.{item(fixture.rent, 3, 700)} });
    try equal(@as(usize, 1), all.get(2027).items.len);
    try equal(@as(u8, 3), all.get(2027).items[0].month);
    try std.testing.expectEqualSlices(u16, &.{ 2026, 2027 }, try all.list(arena.allocator()));
}

test "moves what was planned for an excluded account" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    const max = money.max_leg.cents;
    try ledger.budgets.put(.{ .year = 2027, .items = &.{
        item(fixture.market, 5, 100),
        item(fixture.rent, 5, 50),
        item(fixture.market, 6, max),
        item(fixture.rent, 6, max),
        item(fixture.games, 5, 10),
        item(fixture.market, 7, 3),
    } });
    try ledger.budgets.put(.{ .year = 2028, .items = &.{item(fixture.games, 1, 1)} });

    const removal = @import("domain/ledger.zig").chart.removal;
    try removal.apply(&ledger, a, .{ .account = fixture.market, .rebase = fixture.rent });
    const left = ledger.budgets.get(2027).items;
    try equal(@as(usize, 4), left.len);
    try equal(@as(i64, 150), left[0].amount.cents);
    try equal(max, left[1].amount.cents);
    try equal(item(fixture.rent, 7, 3), left[3]);
    // A destination that isn't planned takes nothing.
    try removal.apply(&ledger, a, .{ .account = fixture.games, .rebase = fixture.bank_a });
    try equal(@as(usize, 3), ledger.budgets.get(2027).items.len);
    try equal(@as(usize, 0), ledger.budgets.get(2028).items.len);
}

test "keeps what an account planned before it got subaccounts, without changing it" {
    var chart = try fixture.chart(gpa);
    defer chart.deinit();
    const stored = [_]Item{ item(fixture.rent, 5, 100), item(fixture.rent, 6, 100) };
    try chart.put(.{ .id = fixture.id(60), .parent = fixture.rent, .name = "Condomínio", .type = .expense });
    const sent = [_]Item{ stored[0], stored[1], item(fixture.salary, 5, 9) };
    try equal(@as(usize, 3), budgets.save(&chart, &stored, .{ .year = 2027, .items = &sent }).done.items.len);
    const changed = [_]Item{item(fixture.rent, 5, 101)};
    try std.testing.expectEqualStrings("budget.item.account", budgets.save(&chart, &stored, .{ .year = 2027, .items = &changed }).refused.key);
}
