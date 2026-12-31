//! The chart of accounts: the tree, its groups and the search. The dialogs are in `chart_form_test.zig`,
//! `chart_filter_test.zig` and `chart_removal_test.zig`, apart so the tests run in parallel: see `build/test_runner.zig`.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const charts = @import("support/chart.zig");
const chart = charts.chart;
const rows = charts.rows;
const screen = charts.screen;
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

test "the chart: the tree, with no balances; a group closes and opens" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.check("chart", canvas.surface());
    const second_level = chart(&desk).tree.closed.count();
    try expect(second_level > 0);
    try desk.click(rows.at(0).at(0).child("toggle"));
    try equal(second_level + 1, chart(&desk).tree.closed.count());
    try desk.click(rows.at(0).at(0).child("toggle"));
    try equal(second_level, chart(&desk).tree.closed.count());
}

test "a click anywhere on a group's row opens or closes it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    const before = chart(&desk).tree.closed.count();
    try desk.click(rows.at(0).at(1));
    try equal(before + 1, chart(&desk).tree.closed.count());
    try desk.click(rows.at(0).at(1));
    try equal(before, chart(&desk).tree.closed.count());
}

test "a chain of accounts deeper than the depth counts is at the greatest depth there is" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const accounts = &book.replica.ledger.chart;
    var parent = (try accounts.rootIds(arena.allocator()))[0];
    const kind = accounts.get(parent).type;

    const fixture = @import("../../domain/fixture.zig");
    for (2000..2300) |number| {
        const id = fixture.id(@intCast(number));
        try accounts.put(.{ .id = id, .parent = parent, .type = kind, .name = "Grupo" });
        parent = id;
    }

    const contexts = @import("infrastructure/ui/screens/context.zig");
    const context: contexts.Context = .{ .book = book, .scratch = arena.allocator(), .period = undefined, .today = undefined };
    try equal(@as(u8, 255), context.depth(parent));
}

test "leaving the screen and coming back closes the second level again" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    const before = chart(&desk).tree.closed.count();
    try desk.expand();
    try equal(@as(u32, 0), chart(&desk).tree.closed.count());
    desk.application.shell.screen = .budget;
    try desk.draw();
    desk.application.shell.screen = .chart;
    try desk.draw();
    try desk.draw();
    try equal(before, chart(&desk).tree.closed.count());
}

test "a root can not be inactivated: the refusal shows as a notice, the tree where it was" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const period = desk.application.shell.period;

    const contexts = @import("infrastructure/ui/screens/context.zig");
    var context: contexts.Context = .{ .book = book, .scratch = arena.allocator(), .period = period, .today = desk.application.today };
    context.catalog = desk.application.catalog;

    const samples = @import("infrastructure/ui/shell/sample.zig");
    const root = samples.rootOf(&book.ledger().chart, .asset);
    try chart(&desk).freeze(&context, root, true);
    try expect(chart(&desk).said.len > 0);
    const toasts = &desk.application.preferences.toasts;
    try equal(@as(u8, 0), toasts.count);
    context.notices = toasts;
    try chart(&desk).freeze(&context, root, true);
    try std.testing.expectEqualStrings(chart(&desk).said.text(), toasts.text(0));
    try desk.draw();
    try equal(@as(i32, 0), desk.rect(screen.child("tree").child("said")).w);
}

test "a net worth below zero shows in red on the net worth screen" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const chart_ = &book.ledger().chart;

    const model = @import("domain/ledger.zig").transaction;

    const ids = @import("domain/shared.zig").id;
    const legs = [_]model.Leg{
        .{ .id = ids.random(book.io), .account = charts.accountNamed(chart_, "Cartão BTG"), .direction = .outgoing, .amount = .of(9_000_000) },
        .{ .id = ids.random(book.io), .account = charts.accountNamed(chart_, "Viagens"), .direction = .incoming, .amount = .of(9_000_000) },
    };

    const actions = @import("infrastructure/ui/shell/actions.zig");
    const refused = try actions.createTransaction(book, arena.allocator(), .{
        .id = ids.random(book.io),
        .description = "Volta ao mundo",
        .date = desk.application.today,
        .realized = true,
        .legs = &legs,
        .source = .{ .random = book.io },
    });
    try expect(refused == null);
    try desk.draw();
    desk.application.shell.screen = .net_worth;
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(screen.child("main").child("figures").child("grown")).w > 0);
}

test "the search keeps the accounts whose name has it and the groups above them, open, ignoring case and accents" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    // Supermercado is under Alimentação, under the root of the expenses, a group closed at first.
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("MERCADO");
    try expect(chart(&desk).tree.searching);
    for (0..3) |index| try expect(desk.rect(rows.at(index)).w > 0);
    try equal(@as(i32, 0), desk.rect(rows.at(3)).w);
    for ("MERCADO") |_| try desk.key(.backspace);
    try desk.write("alimentacao");
    try expect(desk.rect(rows.at(1)).w > 0);
    try equal(@as(i32, 0), desk.rect(rows.at(2)).w);
    // A root by the name it shows, not by the one stored.
    for ("alimentacao") |_| try desk.key(.backspace);
    try desk.write("patrimonio liq");
    try expect(desk.rect(rows.at(0)).w > 0);
}

test "Escape in the search field clears it and ends the search" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.chart);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("MERCADO");
    try expect(chart(&desk).tree.searching);
    try desk.key(.tab);
    try equal(@as(usize, 7), desk.application.shell.search.slice().len);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.key(.escape);
    try equal(@as(usize, 0), desk.application.shell.search.slice().len);
    try expect(!chart(&desk).tree.searching);
}
