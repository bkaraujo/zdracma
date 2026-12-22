//! The Extrato and Lançar over the facades: the statement is the one of the transactions the facade keeps, and every write
//! of an entry goes through it.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;

const charts = @import("../../application/memory_charts.zig");
const transactions = @import("../../application/memory_transactions.zig");
const fixture = @import("../../domain/fixture.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const chart_facades = @import("infrastructure/ui/screens/facade/local/local_chart_facade.zig");
const entry_facades = @import("infrastructure/ui/screens/facade/local/local_entry_facade.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const rows = screen.child("columns").child("main").child("entries").child("rows").child("rows");
const entry = uis.Id.root.child("entry").child("card");
const panel = uis.Id.root.child("drawer").child("panel");
const head = panel.child("head").child("actions");
const legs = panel.child("body").child("content").child("legs").child("rows");
const removal = uis.Id.root.child("removal").child("card");

/// Opens the drawer of row 0 and lets it come in.
fn open(desk: *Desk) !void {
    try desk.click(rows.at(0).at(0));
    try desk.draw();
    try desk.wait(400);
    try desk.draw();
    try desk.draw();
}

/// A desk whose Extrato reads, through the facades over memory, the fixture chart and one entry: Mercado, 50,00 out of
/// Banco A.
const Over = struct {
    desk: Desk,
    ledger: ledgers.Ledger,
    charts: charts.MemoryCharts = .{},
    kept: transactions.MemoryTransactions,
    chart: chart_facades.LocalChartFacade,
    entries: entry_facades.LocalEntryFacade,

    /// With `entries`, the facade of the transactions too; else only the one of the chart.
    fn open(self: *Over, entries: bool) !void {
        try self.desk.init(true);
        self.ledger = try fixture.ledger(gpa);
        self.charts = .{};
        self.kept = .init(gpa);
        try self.kept.kept.put(.{
            .id = fixture.id(900),
            .description = "Mercado",
            .name = "MERCADO 123",
            .date = .{ .year = 2026, .month = 12, .day = 10 },
            .legs = &.{
                .{ .id = fixture.id(901), .account = fixture.bank_a, .direction = .outgoing, .amount = .of(5000), .realized = true },
                .{ .id = fixture.id(902), .account = fixture.market, .direction = .incoming, .amount = .of(5000), .realized = true },
            },
        });
        const use_case: @import("application/usecases/ledger_use_case.zig").LedgerUseCase = .{
            .ledger = &self.ledger,
            .charts = self.charts.repository(),
            .transactions = self.kept.repository(),
        };
        self.chart = .{ .gpa = gpa, .use_case = use_case };
        self.entries = .{ .gpa = gpa, .use_case = use_case };
        const listing = if (entries) self.entries.facade() else null;
        self.desk.application.mirror = .{ .gpa = gpa, .facade = self.chart.facade(), .entries = listing };
        try self.desk.example(.statement);
    }

    fn close(self: *Over) void {
        self.desk.deinit();
        self.kept.deinit();
        self.ledger.deinit();
    }

    fn state(self: *Over) *@import("infrastructure/ui/screens/form/statement.zig").Statement {
        return &self.desk.application.screens.statement;
    }
};

test "the statement is the one of the facades, and the Plano de contas shows no balances" {
    var over: Over = undefined;
    try over.open(true);
    defer over.close();
    try expect(over.desk.rect(rows.at(0)).w > 0);
    try expect(over.desk.rect(rows.at(1)).w == 0);
    try over.desk.click(desks.tools.child("find").child("search"));
    try over.desk.write("123");
    try expect(over.desk.rect(rows.at(0)).w > 0);

    over.desk.application.shell.screen = .chart;
    try over.desk.draw();
    try over.desk.draw();
    try expect(over.desk.rect(screen.child("totals")).w == 0);
    try expect(over.desk.application.mirror.?.ledger != null);
}

test "the Plano de contas lists the chart alone; the transactions come when the statement asks for them" {
    var over: Over = undefined;
    try over.open(true);
    defer over.close();
    const mirror = &over.desk.application.mirror.?;
    try expect(mirror.with_transactions);
    try equal(@as(u32, 1), over.kept.loads);

    mirror.reload();
    over.desk.application.shell.screen = .chart;
    try over.desk.draw();
    try over.desk.draw();
    try expect(!mirror.with_transactions);
    try equal(@as(u32, 1), over.kept.loads);

    over.desk.application.shell.screen = .statement;
    try over.desk.draw();
    try over.desk.draw();
    try expect(mirror.with_transactions);
    try equal(@as(u32, 2), over.kept.loads);
}

test "Lançar writes through the facade" {
    var over: Over = undefined;
    try over.open(true);
    defer over.close();
    const desk = &over.desk;
    try desk.click(desks.tools.child("action"));
    const form = &over.state().entry;
    try expect(form.open);
    form.other = fixture.market;
    try desk.click(entry.child("description"));
    try desk.write("Feira");
    try desk.click(entry.child("figures").child("value_column").child("value"));
    try desk.write("1234");
    try desk.click(entry.child("actions").child("save"));
    try expect(!form.open);
    try equal(@as(u32, 1), over.kept.saved);
    try expect(desk.rect(rows.at(1)).w > 0);
}

test "the drawer edits, reverses and deletes through the facade" {
    var over: Over = undefined;
    try over.open(true);
    defer over.close();
    const desk = &over.desk;
    try open(desk);
    try equal(fixture.id(900), over.state().drawer.shown.?);
    try desk.click(head.child("edit"));
    try desk.click(panel.child("body").child("content").child("note").child("text"));
    try desk.write("Feira de sábado");
    try desk.click(head.child("save"));
    try equal(@as(u32, 1), over.kept.saved);
    try std.testing.expectEqualStrings("Feira de sábado", over.kept.kept.find(fixture.id(900)).?.note.?);

    try desk.click(legs.at(0).child("tools").child("reverse"));
    try equal(@as(u32, 2), over.kept.saved);

    const model = @import("domain/ledger/transaction.zig");
    try equal(model.Status.whole, over.kept.kept.find(fixture.id(900)).?.status());

    try desk.click(head.child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try equal(@as(u32, 1), over.kept.removed);
    try desk.wait(400);
    try desk.draw();
    try desk.draw();
    try expect(over.state().drawer.shown == null);
    try expect(desk.rect(rows.at(0)).w == 0);
}

test "a storage that does not answer is shown over the last statement, and asking again lists again" {
    var over: Over = undefined;
    try over.open(true);
    defer over.close();
    const desk = &over.desk;
    over.kept.fail = true;
    try open(desk);
    try desk.click(head.child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try expect(over.state().removal.said.len > 0);
    try desk.key(.escape);
    try desk.key(.escape);
    try desk.wait(400);
    try desk.draw();
    try desk.draw();
    try expect(desk.rect(screen.child("failure")).w > 0);
    try expect(desk.rect(rows.at(0)).w > 0);
    over.kept.fail = false;
    try desk.click(screen.child("reload"));
    try expect(desk.application.mirror.?.failure == null);
}

test "without a statement yet the screen says why, and has no dialogs" {
    var over: Over = undefined;
    try over.desk.init(true);
    defer over.desk.deinit();
    over.ledger = try fixture.ledger(gpa);
    defer over.ledger.deinit();
    over.kept = .init(gpa);
    defer over.kept.deinit();
    over.kept.fail = true;
    over.charts = .{};
    const use_case: @import("application/usecases/ledger_use_case.zig").LedgerUseCase = .{
        .ledger = &over.ledger,
        .charts = over.charts.repository(),
        .transactions = over.kept.repository(),
    };
    over.chart = .{ .gpa = gpa, .use_case = use_case };
    over.entries = .{ .gpa = gpa, .use_case = use_case };
    over.desk.application.mirror = .{ .gpa = gpa, .facade = over.chart.facade(), .entries = over.entries.facade() };
    try over.desk.example(.statement);
    try expect(over.desk.rect(screen.child("failure")).w > 0);
    try over.desk.click(desks.tools.child("action"));
    try expect(!over.state().entry.open);
}

test "with only the facade of the chart, the statement is the book's" {
    var over: Over = undefined;
    try over.open(false);
    defer over.close();
    try expect(over.desk.rect(rows.at(1)).w > 0);
    try equal(@as(u32, 0), over.kept.loads);
}
