const std = @import("std");
const equal = std.testing.expectEqual;
const equalText = std.testing.expectEqualStrings;
const gpa = std.testing.allocator;

const fixture = @import("../domain/fixture.zig");

test "closing moves the limit of the ledger and null reopens it" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();

    const memory = @import("memory_charts.zig");
    var charts: memory.MemoryCharts = .{};

    const ledgers = @import("application/usecases/ledger_use_case.zig");
    const use_case: ledgers.LedgerUseCase = .{ .ledger = &ledger, .charts = charts.repository(), .transactions = @import("memory_transactions.zig").unused() };

    use_case.close(.{ .year = 2026, .month = 9 });
    try equal(@as(u16, 2026), ledger.closed.?.year);
    use_case.close(null);
    try std.testing.expect(ledger.closed == null);
}

test "the budget keeps what the rule accepts and nothing else" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();

    const budgets = @import("application/usecases/budget_use_case.zig");
    const use_case: budgets.BudgetUseCase = .{ .ledger = &ledger };
    const rent: @import("domain/budget/budget.zig").Item = .{ .account = fixture.rent, .month = 5, .amount = .of(100) };

    try equal(@as(usize, 0), use_case.get(2027).items.len);
    try equalText("budget.year.range", (try use_case.save(.{ .year = 1899, .items = &.{rent} })).refused.key);
    try equal(@as(usize, 0), use_case.get(1899).items.len);
    try equal(@as(usize, 1), (try use_case.save(.{ .year = 2027, .items = &.{rent} })).done.items.len);
    try equal(@as(usize, 1), use_case.get(2027).items.len);
}

test "the reports read the ledger and refuse a span without months" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();

    const reports = @import("application/usecases/reporting_use_case.zig");
    const use_case: reports.ReportingUseCase = .{ .ledger = &ledger };

    const date = @import("domain/shared/date.zig");
    const first: date.YearMonth = .{ .year = 2026, .month = 1 };

    const evolution = try use_case.evolution(arena.allocator(), .{ .first = first, .span = 3, .today = .{ .year = 2026, .month = 2, .day = 1 } });
    try equal(@as(usize, 3), evolution.done.months.len);
    const worth = try use_case.netWorth(arena.allocator(), first, 2);
    try equal(@as(usize, 2), worth.done.worth.len);
    try equalText("report.span.positive", (try use_case.netWorth(arena.allocator(), first, 0)).refused.key);
}

test "a chain of accounts deeper than the depth counts is listed, at the greatest depth there is" {
    var ledger = try fixture.ledger(gpa);
    defer ledger.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var parent = fixture.expense;
    for (2000..2300) |number| {
        const id = fixture.id(@intCast(number));
        try ledger.chart.put(.{ .id = id, .parent = parent, .type = .expense, .name = "Grupo" });
        parent = id;
    }

    const memory = @import("memory_charts.zig");
    var charts: memory.MemoryCharts = .{};
    const ledgers = @import("application/usecases/ledger_use_case.zig");
    const use_case: ledgers.LedgerUseCase = .{ .ledger = &ledger, .charts = charts.repository(), .transactions = @import("memory_transactions.zig").unused() };
    var deepest: u8 = 0;
    for (try use_case.chart(arena.allocator())) |entry| deepest = @max(deepest, entry.depth);
    try equal(@as(u8, 255), deepest);

    const contexts = @import("infrastructure/ui/screens/context.zig");
    const context: contexts.Context = .{ .book = undefined, .scratch = arena.allocator(), .period = undefined, .today = undefined, .shown = &ledger };
    try equal(@as(u8, 255), context.depth(parent));
}
