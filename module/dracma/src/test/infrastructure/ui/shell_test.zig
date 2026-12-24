const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const contexts = @import("infrastructure/ui/screens/context.zig");
const samples = @import("infrastructure/ui/shell/sample.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

test "the period's text, the month closed's, money, days and percents" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const a = arena.allocator();
    try strings("dezembro de 2026", try shells.periodText(a, .{ .year = 2026, .month = 12 }, .month));
    try strings("2026", try shells.periodText(a, .{ .year = 2026, .month = 12 }, .year));
    try strings("1.234,50", try contexts.cents(a, 123_450));
    try strings("05/01/2027", try contexts.day(a, .{ .year = 2027, .month = 1, .day = 5 }));
    try strings("49,50%", try contexts.percent(a, 495, 1000));
    try strings("-12,00%", try contexts.percent(a, -12, 100));
    try strings("0,00%", try contexts.percent(a, 5, 0));
    try strings("66,67%", try contexts.percent(a, 2, 3));
}

test "each screen's top bar" {
    const screens = @import("infrastructure/ui/screens/screens.zig");
    try equal(shells.Period.month, screens.top(.statement).period);
    try strings("Lançar", screens.top(.statement).action.?);
    try equal(shells.Period.month, screens.top(.installments).period);
    try equal(shells.Period.year, screens.top(.budget).period);
    try equal(shells.Period.none, screens.top(.chart).period);
    try equal(shells.Period.none, screens.top(.about).period);
}

test "without a book: the screens say so, Sobre still shows" {
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    try desk.draw();
    try expect(desk.rect(desks.content.child("missing")).w > 0);
    try desk.click(desks.side.child("foot").child("about"));
    try equal(shells.Screen.about, desk.application.shell.screen);
    try expect(desk.rect(desks.content.child("about")).w > 0);
}

test "an empty book offers the example; the menu, the period and the search" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.draw();
    try desk.check("shell_empty", canvas.surface());
    try desk.click(desks.content.child("empty").child("sample"));
    try expect(desk.application.book.?.ledger().transactions.all().len > 0);
    try equal(shells.Screen.home, desk.application.shell.screen);
    try expect(desk.rect(desks.content.child("screen").child("summary")).w > 0);
    try desk.visit(.statement);
    try desk.click(desks.tools.child("period").child("previous"));

    const date = @import("domain/shared/date.zig");
    try equal(date.YearMonth{ .year = 2026, .month = 11 }, desk.application.shell.period);
    try desk.click(desks.tools.child("period").child("next"));
    try desk.click(desks.tools.child("period").child("next"));
    try equal(date.YearMonth{ .year = 2027, .month = 1 }, desk.application.shell.period);
    try desk.visit(.budget);
    try desk.click(desks.tools.child("period").child("previous"));
    try equal(date.YearMonth{ .year = 2026, .month = 1 }, desk.application.shell.period);
    try desk.visit(.chart);
    try expect(desk.rect(desks.tools.child("period")).w == 0);
    try desk.click(desks.tools.child("action"));
    try expect(desk.application.screens.chart.form.open);
    try desk.key(.escape);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("mercado");
    try strings("mercado", desk.application.shell.search.slice());
}

test "an empty book is written from its screens: Lançar, Novo projeto and a cell of the budget" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    const book = &desk.application.book.?;
    try desk.draw();
    const app_screens = &desk.application.screens;
    try desk.visit(.statement);
    try desk.click(desks.tools.child("action"));
    try expect(app_screens.statement.entry.open);
    try desk.key(.escape);
    try desk.visit(.projects);
    try desk.click(desks.tools.child("action"));
    try expect(app_screens.projects.project.open);

    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    try desk.click(uis.Id.root.child("project").child("card").child("name"));
    try desk.write("Reforma");
    try desk.click(uis.Id.root.child("project").child("card").child("actions").child("save"));
    try equal(@as(usize, 1), book.ledger().projects.projects.count());

    const budgets = @import("support/budget.zig");
    try desk.visit(.budget);
    try desk.draw();
    try desk.click(budgets.values.at(0).at(2));
    try desk.write("100000");
    try desk.key(.enter);
    try equal(@as(usize, 1), book.ledger().budgets.get(2026).items.len);
    try expect(book.ledger().transactions.all().len == 0);
    for ([_]shells.Screen{ .home, .installments, .evolution, .net_worth }) |each| {
        try desk.visit(each);
        try expect(desk.rect(desks.content.child("empty").child("sample")).w > 0);
    }
}

test "the example fails over a book that has its accounts; the month closed shows in the menu" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    const book = &desk.application.book.?;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    try samples.fill(book, arena.allocator(), desk.application.today);

    const actions = @import("infrastructure/ui/shell/actions.zig");
    for (book.ledger().projects.archived.keys()) |project| {
        try expect(try actions.archiveProject(book, arena.allocator(), project, null) == null);
    }
    while (book.ledger().transactions.all().len > 0) {
        const first = book.ledger().transactions.all()[0].id;
        try expect(try actions.deleteTransaction(book, arena.allocator(), first) == null);
    }
    try expect(try actions.close(book, arena.allocator(), .{ .year = 2026, .month = 11 }) == null);
    try desk.draw();
    try desk.click(desks.content.child("empty").child("sample"));
    try expect(desk.application.screens.said.len > 0);
    try desk.draw();
    try equal(@as(i32, 0), desk.rect(desks.content.child("empty").child("said")).w);
    const toasts = &desk.application.preferences.toasts;
    try std.testing.expectEqualStrings(desk.application.screens.said, toasts.text(toasts.count - 1));
    try desk.check("shell_closed", canvas.surface());
}

test "the context names accounts, and a dash for one no longer there; the search ignores case" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    const book = &desk.application.book.?;
    var context: contexts.Context = .{ .book = book, .scratch = gpa, .period = .{ .year = 2026, .month = 12 }, .today = desk.application.today };
    const assets = samples.rootOf(&book.ledger().chart, .asset);
    try expect(context.name(assets).len > 0);
    try strings("—", context.name(@splat(9)));
    try expect(context.matches("Mercado"));
    context.search = "MERC";
    try expect(context.matches("Supermercado"));
    try expect(!context.matches("Aluguel"));
    const refused = @import("domain/shared/refusal.zig").Refusal.rule("account.root.not_inactivable");
    try strings("account.root.not_inactivable", try context.refusal(refused));
}

test "the period stays in the years 1 to 9999, where every screen is drawn" {
    const date = @import("domain/shared/date.zig");
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const shell = &desk.application.shell;
    const ends = [_]struct { date.YearMonth, []const u8 }{
        .{ .{ .year = 1, .month = 1 }, "previous" }, .{ .{ .year = 9999, .month = 12 }, "next" },
    };
    for (ends) |end| {
        for ([_]shells.Screen{ .statement, .installments, .budget, .evolution, .net_worth }) |each| {
            shell.period = end[0];
            shell.screen = each;
            try desk.draw();
            try desk.draw();
            try desk.click(desks.tools.child("period").child(end[1]));
            try equal(end[0], shell.period);
        }
    }
}
