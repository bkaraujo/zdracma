const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const actions = @import("infrastructure/ui/shell/actions.zig");
const statements = @import("infrastructure/ui/screens/form/statement.zig");
const model = @import("domain/ledger/transaction.zig");
const ids = @import("domain/shared/id.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const rows = screen.child("entries").child("rows").child("rows");
const entry = uis.Id.root.child("entry").child("card");
const panel = uis.Id.root.child("drawer").child("panel");

fn state(desk: *Desk) *statements.Statement {
    return &desk.application.screens.statement;
}

fn named(desk: *Desk, name: []const u8) ids.Id {
    for (desk.application.book.?.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}

/// The first transaction whose description is `name`.
fn entryOf(desk: *Desk, name: []const u8) ?*const model.Transaction {
    for (desk.application.book.?.ledger().transactions.all()) |*transaction| {
        if (std.mem.eql(u8, transaction.shown(), name)) return transaction;
    }
    return null;
}

fn find(desk: *Desk, id: ids.Id) *const model.Transaction {
    return desk.application.book.?.ledger().transactions.find(id).?;
}

/// Opens the drawer of the row that shows `name`; its transaction.
fn rowOf(desk: *Desk, name: []const u8) !ids.Id {
    var index: usize = 0;
    while (index < 40) : (index += 1) {
        if (desk.rect(rows.at(index)).w == 0) continue;
        state(desk).drawer.shown = null;
        try desk.draw();
        try desk.click(rows.at(index).at(2));
        const shown = state(desk).drawer.shown orelse continue;
        if (std.mem.eql(u8, find(desk, shown).shown(), name)) return shown;
    }
    return error.NotFound;
}

test "the statement: the month of the first account, its figures and entries; tabs, chips and the sum of a pick" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(screen.child("accounts").at(2));
    try equal(named(&desk, "Nubank"), state(&desk).account.?);
    try desk.check("statement", canvas.surface());
    try desk.click(rows.at(0).at(0).child("pick"));
    try desk.click(rows.at(1).at(0).child("pick"));
    try desk.click(rows.at(1).at(0).child("pick"));
    try equal(@as(usize, 1), state(&desk).picked.count());
    try expect(desk.rect(screen.child("foot")).w > 0);
    try desk.click(screen.child("foot").child("clear"));
    try equal(@as(usize, 0), state(&desk).picked.count());
    try desk.click(screen.child("show").at(0));
    try desk.click(screen.child("show").at(2));
    try expect(desk.rect(rows.at(0)).w > 0);
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("zzz");
    try expect(desk.rect(rows.at(0)).w == 0);
}

test "the drawer of an entry, closed by Escape; Editar keeps the note; Excluir" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(screen.child("accounts").at(2));
    try desk.click(rows.at(0).at(2));
    try expect(state(&desk).drawer.shown != null);
    try desk.check("statement_drawer", canvas.surface());
    try desk.key(.escape);
    try expect(state(&desk).drawer.shown == null);
    const rent = try rowOf(&desk, "Aluguel");
    try desk.click(panel.child("actions").child("edit"));
    try expect(state(&desk).entry.editing != null);
    try desk.click(entry.child("note"));
    try desk.write("Contrato novo");
    try desk.click(entry.child("actions").child("save"));
    try expect(!state(&desk).entry.open);
    try std.testing.expectEqualStrings("Contrato novo", find(&desk, rent).note.?);
    _ = try rowOf(&desk, "Aluguel");
    try expect(desk.rect(panel.child("note")).w > 0);
    try desk.click(panel.child("actions").child("edit"));
    try desk.key(.escape);
    _ = try rowOf(&desk, "Salário");
    try desk.click(panel.child("actions").child("edit"));
    try equal(@as(usize, 1), state(&desk).entry.kind);
    try desk.click(entry.child("actions").child("cancel"));
    try expect(!state(&desk).entry.open);
    _ = try rowOf(&desk, "Aluguel");
    const before = desk.application.book.?.ledger().transactions.all().len;
    try desk.click(panel.child("actions").child("delete"));
    try equal(before, desk.application.book.?.ledger().transactions.all().len + 1);
    try expect(state(&desk).drawer.shown == null);
}

test "Estornar an entry and an installment plan; Editar is not offered for a plan" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(screen.child("accounts").at(2));
    const rent = try rowOf(&desk, "Aluguel");
    try desk.click(panel.child("actions").child("reverse"));
    try equal(model.Status.whole, find(&desk, rent).status());
    try expect(desk.rect(panel.child("actions").child("reverse")).w == 0);
    try desk.key(.escape);
    try desk.click(screen.child("accounts").at(4));
    const trip = try rowOf(&desk, "Passagens");
    try expect(desk.rect(panel.child("plan")).w > 0);
    try expect(desk.rect(panel.child("actions").child("edit")).w == 0);
    try desk.click(panel.child("actions").child("reverse"));
    try equal(model.Status.whole, find(&desk, trip).status());
}

test "in a closed month the drawer says why it can't excluir; an entry gone closes it" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(screen.child("accounts").at(2));
    try desk.click(desks.tools.child("period").child("previous"));
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    try actions.close(book, arena.allocator(), .{ .year = 2026, .month = 11 });
    _ = try rowOf(&desk, "Aluguel");
    try desk.click(panel.child("actions").child("delete"));
    try expect(state(&desk).drawer.said.len > 0);
    try expect(state(&desk).drawer.shown != null);
    try actions.close(book, arena.allocator(), null);
    try expect(try actions.deleteTransaction(book, arena.allocator(), state(&desk).drawer.shown.?) == null);
    try desk.draw();
    try expect(state(&desk).drawer.shown == null);
}

test "Lançar: what is missing, then a saída; an entrada in installments; the refusal of the ledger" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const before = desk.application.book.?.ledger().transactions.all().len;
    try desk.click(desks.tools.child("action"));
    const form = &state(&desk).entry;
    try expect(form.open);
    try desk.click(entry.child("actions").child("save"));
    try expect(form.said.len > 0);
    try desk.check("statement_entry", canvas.surface());
    try desk.click(entry.child("sides").at(1).child("list").at(1));
    try desk.click(entry.child("actions").child("save"));
    form.other = named(&desk, "Supermercado");
    form.account = null;
    try desk.click(entry.child("actions").child("save"));
    try desk.click(entry.child("sides").at(0).child("list").at(4));
    try equal(named(&desk, "Nubank"), form.account.?);
    try desk.click(entry.child("description"));
    try desk.write("Feira");
    try desk.click(entry.child("figures").child("value_column").child("value"));
    try desk.write("12345");
    try desk.click(entry.child("actions").child("save"));
    try equal(before + 1, desk.application.book.?.ledger().transactions.all().len);
    try equal(@as(i64, 12345), entryOf(&desk, "Feira").?.amount().cents);
    try desk.click(desks.tools.child("action"));
    try desk.click(entry.child("kind").at(1));
    form.other = named(&desk, "Salário");
    try desk.click(entry.child("sides").at(0).child("list").at(4));
    try desk.click(entry.child("description"));
    try desk.write("Bônus");
    try desk.click(entry.child("figures").child("plan_column").child("installments"));
    try desk.write("x");
    try desk.click(entry.child("actions").child("save"));
    try expect(form.open);
    try form.installments.set("0");
    try desk.click(entry.child("actions").child("save"));
    try expect(form.open);
    try form.installments.set("3");
    try desk.click(entry.child("realized"));
    try desk.click(entry.child("actions").child("save"));
    try expect(form.said.len > 0);
    try desk.click(entry.child("figures").child("value_column").child("value"));
    try desk.write("900");
    try desk.click(entry.child("figures").child("day_column").child("day"));
    try desk.key(.enter);
    try desk.click(entry.child("actions").child("save"));
    try expect(!form.open);
    try equal(@as(u16, 3), entryOf(&desk, "Bônus").?.installments);
}

test "with no account with a statement, the statement says how to start" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(screen.child("accounts").at(0));
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    for ([_][]const u8{ "Carteira", "Itaú", "Nubank", "Corretora", "Cartão BTG" }) |name| {
        try expect(try actions.freezeAccount(book, arena.allocator(), named(&desk, name), true) == null);
    }
    try desk.draw();
    try expect(desk.rect(screen.child("none")).w > 0);
    try desk.click(desks.tools.child("action"));
    try expect(state(&desk).entry.open);
    try equal(@as(?ids.Id, null), state(&desk).entry.account);
}

test "the color of a category is its group's" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const context: @import("infrastructure/ui/screens/context.zig").Context = .{
        .book = book,
        .scratch = arena.allocator(),
        .period = .{ .year = 2026, .month = 12 },
        .today = desk.application.today,
    };
    try equal(statements.colorOf(&context, named(&desk, "Supermercado")), statements.colorOf(&context, named(&desk, "Alimentação")));
    const chart = &book.ledger().chart;
    const root = @import("infrastructure/ui/shell/sample.zig").rootOf(chart, .expense);
    _ = statements.colorOf(&context, root);
}
