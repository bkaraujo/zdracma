const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;

const model = @import("domain/ledger.zig").transaction;
const ids = @import("domain/shared.zig").id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const statements = @import("infrastructure/ui/screens/form/statement.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;
const fake = @import("support/fake.zig");

var canvas: fake.Canvas(desks.width, desks.height, desks.width) = .{};

const screen = desks.content.child("screen");
const side = screen.child("columns").child("side");
const main = screen.child("columns").child("main");
const rows = main.child("entries").child("rows").child("rows");
const entry = uis.Id.root.child("entry").child("card");
const panel = uis.Id.root.child("drawer").child("panel");
const head = panel.child("head").child("actions");
const body = panel.child("body").child("content");
const legs = body.child("legs").child("rows");
const removal = uis.Id.root.child("removal").child("card");

fn state(desk: *Desk) *statements.Statement {
    return &desk.application.screens.statement;
}

/// What the screens get, on the book, in December of 2026.
fn contextOf(desk: *Desk, scratch: std.mem.Allocator) contexts.Context {
    return .{ .book = &desk.application.book.?, .scratch = scratch, .period = .{ .year = 2026, .month = 12 }, .today = desk.application.today };
}

fn named(desk: *Desk, name: []const u8) ids.Id {
    for (desk.application.book.?.ledger().chart.accounts.values()) |account| {
        if (std.mem.eql(u8, account.name, name)) return account.id;
    }
    return @splat(0);
}

fn groupOf(desk: *Desk, id: ids.Id) usize {
    return switch (desk.application.book.?.ledger().chart.get(id).type) {
        .bank, .cash => 0,
        .credit => 1,
        else => 2,
    };
}

/// The box of account `name`, in group `group` (0 Banco, 1 Cartão de crédito, 2 Corretora): the list has a row for the
/// title of each group that has accounts, then one for each of them.
fn box(desk: *Desk, group: usize, name: []const u8) !uis.Id {
    const accounts = state(desk).report.value.statement.accounts;
    var place: usize = 0;
    for (0..group + 1) |each| {
        var count: usize = 0;
        for (accounts) |account| {
            if (@intFromEnum(account.group) != each) continue;
            if (each == group and std.mem.eql(u8, account.name, name)) {
                return side.child("accounts").child("list").child("rows").at(place + 1 + count).child("box");
            }
            count += 1;
        }
        if (count > 0) place += 1 + count;
    }
    return error.NotFound;
}

/// The first account the report counts.
fn firstCounted(desk: *Desk) ids.Id {
    for (state(desk).report.value.statement.accounts) |account| {
        if (account.checked) return account.id;
    }
    unreachable;
}

/// Whether the boxes checked by hand count account `name`.
fn countedIn(desk: *Desk, name: []const u8) bool {
    for (state(desk).chosen orelse return false) |id| {
        if (ids.eql(id, named(desk, name))) return true;
    }
    return false;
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

/// Option `index` of the open list `popup`.
fn option(popup: uis.Id, index: usize) uis.Id {
    return popup.child("box").child("options").at(index);
}

/// Lets the drawer come in, or go.
fn settle(desk: *Desk) !void {
    try desk.draw();

    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    try desk.wait(drawers.coming + 40);
    try desk.draw();
    try desk.draw();
}

/// Opens the drawer of the row that shows `name`; its transaction.
fn rowOf(desk: *Desk, name: []const u8) !ids.Id {
    var index: usize = 0;
    while (index < 40) : (index += 1) {
        state(desk).drawer.close();
        try settle(desk);
        if (desk.rect(rows.at(index)).w == 0) continue;
        try desk.click(rows.at(index).at(0));
        const shown = state(desk).drawer.shown orelse continue;
        if (std.mem.eql(u8, find(desk, shown).shown(), name)) {
            try settle(desk);
            return shown;
        }
    }
    return error.NotFound;
}

/// The undoing line of `found` of `kind` (and `cents`, unless null): its place among them.
fn undoing(desk: *Desk, found: ids.Id, kind: model.LegKind, cents: ?i64) !usize {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    const lines = @import("domain/ledger.zig").transaction.lines;
    for (try lines.of(arena.allocator(), find(desk, found).*, .undoing), 0..) |line, index| {
        if (line.kind == kind and (cents == null or line.amount.cents == cents.?)) return index;
    }
    return error.NotFound;
}

test "the statement: the banks checked; what is counted, by click and by keyboard; the accounts by hand; the search" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try expect(desk.rect(rows.at(0)).w > 0);
    try desk.check("statement", canvas.surface());
    try desk.click(try box(&desk, 1, "Cartão BTG"));
    try expect(countedIn(&desk, "Cartão BTG"));
    try desk.click(side.child("show").at(0));
    try desk.key(.down);
    try equal(@as(usize, 1), state(&desk).show);
    try desk.key(.up);
    try desk.key(.up);
    try equal(@as(usize, 0), state(&desk).show);
    try desk.click(side.child("show").at(2));
    try desk.key(.down);
    try expect(desk.rect(rows.at(0)).w > 0);
    try desk.click(side.child("show").at(1));

    try desk.click(rows.at(0).at(4).child("delete"));
    try expect(state(&desk).removal.open());
    try desk.click(removal.child("actions").child("cancel"));
    try expect(!state(&desk).removal.open());

    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("zzz");
    try expect(desk.rect(rows.at(0)).w == 0);
    try expect(desk.rect(main.child("foot")).w > 0);
    for ([_]struct { usize, []const u8 }{ .{ 0, "Itaú" }, .{ 0, "Nubank" }, .{ 1, "Cartão BTG" } }) |each| {
        try desk.click(try box(&desk, each[0], each[1]));
    }
    try expect(desk.rect(main.child("empty")).w > 0);
}

test "the drawer comes in, and goes by Escape, by its close and by a click outside" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try equal(@as(?i64, null), state(&desk).wake(desk.now));
    try desk.click(rows.at(0).at(2).child("name"));
    try expect(state(&desk).drawer.shown != null);
    try equal(@as(?i64, desk.now + 16), desk.application.screens.wake(.statement, desk.now));
    try equal(@as(?i64, desk.now + 16), desk.application.app().wake());
    try desk.draw();
    try desk.wait(100);
    try expect(state(&desk).drawer.presence(desk.now) > 0.5);
    try expect(state(&desk).drawer.presence(desk.now) < 1);
    try settle(&desk);
    try equal(@as(?i64, null), state(&desk).wake(desk.now));
    try desk.check("statement_drawer", canvas.surface());
    try desk.key(.escape);
    try expect(state(&desk).wake(desk.now) != null);
    try settle(&desk);
    try expect(state(&desk).drawer.shown == null);
    try equal(@as(?i64, null), desk.application.screens.wake(.home, desk.now));

    _ = try rowOf(&desk, "Aluguel");
    state(&desk).drawer.close();
    try equal(@as(f32, 1), state(&desk).drawer.presence(desk.now));
    try equal(@as(?i64, desk.now), state(&desk).wake(desk.now));
    try settle(&desk);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const context = contextOf(&desk, arena.allocator());
    try state(&desk).drawer.show(&context, entryOf(&desk, "Aluguel").?, false);
    try equal(@as(f32, 0), state(&desk).drawer.presence(desk.now));
    try settle(&desk);
    try desk.click(panel.child("head").child("close"));
    try settle(&desk);
    try expect(state(&desk).drawer.shown == null);
    _ = try rowOf(&desk, "Aluguel");
    try desk.click(uis.Id.root.child("drawer"));
    try settle(&desk);
    try expect(state(&desk).drawer.shown == null);
}

test "Editar in the drawer: the title, the mark, the note, a line's value; Cancelar; the pencil" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const rent = try rowOf(&desk, "Aluguel");
    try desk.click(head.child("edit"));
    try expect(state(&desk).drawer.edit.editing());
    try desk.check("statement_edit", canvas.surface());
    state(&desk).drawer.edit.title.clear();
    try desk.click(panel.child("head").child("title"));
    try desk.write("Aluguel novo");
    try desk.click(body.child("note").child("text"));
    try desk.write("Contrato novo");
    state(&desk).drawer.edit.rows.items[0].cents = 0;
    try desk.click(legs.at(0).child("value"));
    try desk.write("150000");
    try desk.click(head.child("save"));
    try expect(!state(&desk).drawer.edit.editing());
    try std.testing.expectEqualStrings("Contrato novo", find(&desk, rent).note.?);
    try std.testing.expectEqualStrings("Aluguel novo", find(&desk, rent).shown());
    try equal(@as(i64, 150000), find(&desk, rent).amount().cents);

    try desk.click(head.child("edit"));
    const situation = body.child("facts").child("status").child("realized").child("choice");
    try desk.click(situation.at(1));
    try expect(!state(&desk).drawer.edit.realized);
    try desk.check("statement_planned", canvas.surface());
    try desk.click(situation.at(1));
    try expect(!state(&desk).drawer.edit.realized);
    try desk.click(situation.at(0));
    try expect(state(&desk).drawer.edit.realized);
    try desk.click(situation.at(1));
    try desk.click(head.child("cancel"));
    try expect(!state(&desk).drawer.edit.editing());
    try expect(find(&desk, rent).realized);
    state(&desk).drawer.close();
    try settle(&desk);

    try desk.click(rows.at(0).at(4).child("edit"));
    try expect(state(&desk).drawer.edit.editing());
}

test "the lines while editing: one added, one taken out, what is missing; a day, accounts and a project" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    try expect(try actions.freezeAccount(&desk.application.book.?, arena.allocator(), named(&desk, "Corretora"), true) == null);
    const rent = try rowOf(&desk, "Aluguel");
    const drawer = &state(&desk).drawer;
    try desk.click(head.child("edit"));
    try desk.click(body.child("legs").child("top").child("add"));
    try equal(@as(usize, 2), drawer.edit.rows.items.len);
    try drawer.edit.rows.items[0].installment.set("0");
    try desk.click(head.child("save"));
    try expect(drawer.said.len > 0);
    drawer.edit.rows.items[1].from = named(&desk, "Nubank");
    try desk.click(head.child("save"));
    drawer.edit.rows.items[1].to = named(&desk, "Supermercado");
    try desk.click(head.child("save"));
    try expect(drawer.said.len > 0);
    try desk.click(legs.at(1).child("tools").child("delete"));
    try equal(@as(usize, 1), drawer.edit.rows.items.len);

    try desk.click(legs.at(0).child("from"));
    try expect(drawer.edit.rows.items[0].lists[0].open);
    try desk.key(.escape);
    try expect(drawer.shown != null);
    try desk.click(legs.at(0).child("from"));
    try desk.write("Nubank");
    // Under Ativo and Contas bancárias, which only show where it is.
    try desk.click(option(uis.Id.root.at(0).child("from"), 1));
    try expect(drawer.edit.rows.items[0].lists[0].open);
    try desk.click(option(uis.Id.root.at(0).child("from"), 2));
    try equal(named(&desk, "Nubank"), drawer.edit.rows.items[0].from.?);
    try desk.click(legs.at(0).child("to"));
    try desk.write("Supermercado");
    try desk.click(option(uis.Id.root.at(0).child("to"), 2));
    try equal(named(&desk, "Supermercado"), drawer.edit.rows.items[0].to.?);
    try desk.click(legs.at(0).child("project").child("list"));
    try desk.click(option(uis.Id.root.at(0).child("project"), 1));
    try expect(drawer.edit.rows.items[0].line.item != null);
    try desk.click(legs.at(0).child("installment"));
    try desk.write("2");
    try desk.click(legs.at(0).child("memo"));
    try desk.write("Dezembro");
    try desk.click(legs.at(0).child("when").child("day"));
    try expect(drawer.edit.picker.open);
    try desk.key(.escape);
    try expect(drawer.shown != null);
    try desk.click(legs.at(0).child("when").child("day"));
    try desk.key(.right);
    try desk.key(.enter);
    try expect(!drawer.edit.picker.open);
    try equal(@as(u8, 9), drawer.edit.rows.items[0].day.day);
    // What is paid at once has no installment 20.
    try desk.click(head.child("save"));
    try expect(drawer.edit.editing() and drawer.said.len > 0);
    try drawer.edit.rows.items[0].installment.set("");
    try desk.click(head.child("save"));
    try expect(!drawer.edit.editing());
    var memo: ?[]const u8 = null;
    for (find(&desk, rent).legs) |leg| memo = leg.memo orelse memo;
    try std.testing.expectEqualStrings("Dezembro", memo.?);

    try desk.click(legs.at(0).child("tools").child("link"));
    try expect(drawer.edit.editing());
    try expect(drawer.edit.rows.items[0].lists[2].open);
    try desk.key(.escape);
    try expect(!drawer.edit.rows.items[0].lists[2].open);
    try desk.click(head.child("cancel"));
    try expect(!drawer.edit.editing());
    try desk.click(legs.at(0).child("tools").child("delete"));
    try expect(drawer.edit.editing());
    try equal(@as(usize, 0), drawer.edit.rows.items.len);
    drawer.edit.drop(3);
    drawer.edit.reveal(3, .from);
}

test "of refunds alike but for the day the one taken back is the one clicked; one that names no item doesn't stop the app" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const book = &desk.application.book.?;
    const today = desk.application.today;
    const rent = try rowOf(&desk, "Aluguel");
    try desk.click(head.child("edit"));
    try desk.click(legs.at(0).child("memo"));
    try desk.write("Dezembro");
    try desk.click(head.child("save"));

    const reversals = @import("domain/ledger.zig").transaction.reversal;
    var later = today;
    later.day += 1;
    const refunds = [_]reversals.Refund{
        .{ .item = "Dezembro", .amount = .of(5000), .day = today },
        .{ .item = "Dezembro", .amount = .of(5000), .day = later },
    };
    const spec: reversals.ReverseSpec = .{ .id = rent, .refunds = &refunds, .source = .{ .random = book.io } };
    try expect(try actions.reverseTransaction(book, a, spec) == null);
    try desk.draw();
    try desk.click(body.child("reversals").at(1).child("tools").child("delete"));
    var kept = try reversals.kept(a, find(&desk, rent).*);
    try equal(@as(usize, 1), kept.refunds.len);
    try equal(today, kept.refunds[0].day);

    var old = find(&desk, rent).*;
    const written = try a.dupe(model.Leg, old.legs);
    for (written) |*leg| {
        if (leg.kind == .refund) leg.memo = null;
    }
    old.legs = written;
    try book.replica.ledger.transactions.put(old);
    try desk.draw();
    try desk.click(body.child("reversals").at(0).child("tools").child("delete"));
    kept = try reversals.kept(a, find(&desk, rent).*);
    try equal(@as(usize, 0), kept.refunds.len);
}

test "Estornar a line and take back reversals and refunds; a plan's year; Excluir asks first" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const today = desk.application.today;
    const rent = try rowOf(&desk, "Aluguel");
    try expect(desk.rect(body.child("reversals").child("none")).w > 0);
    try desk.click(legs.at(0).child("tools").child("reverse"));
    try equal(model.Status.whole, find(&desk, rent).status());
    try expect(desk.rect(legs.at(0).child("tools").child("reverse")).w == 0);
    try desk.click(body.child("reversals").at(0).child("tools").child("delete"));
    try equal(model.Status.none, find(&desk, rent).status());

    // Two refunds of the item "Dezembro"; the first goes. What is left of them refuses the reversal of the whole.
    try desk.click(head.child("edit"));
    try desk.click(legs.at(0).child("memo"));
    try desk.write("Dezembro");
    try desk.click(head.child("save"));

    const reversals = @import("domain/ledger.zig").transaction.reversal;
    const refunds = [_]reversals.Refund{
        .{ .item = "Dezembro", .amount = .of(10000), .day = today },
        .{ .item = "Dezembro", .amount = .of(5000), .day = today },
    };
    const spec: reversals.ReverseSpec = .{ .id = rent, .refunds = &refunds, .source = .{ .random = book.io } };
    try expect(try actions.reverseTransaction(book, arena.allocator(), spec) == null);
    try desk.draw();
    try desk.click(body.child("reversals").at(try undoing(&desk, rent, .refund, 10000)).child("tools").child("delete"));
    var kept = try reversals.kept(arena.allocator(), find(&desk, rent).*);
    try equal(@as(usize, 1), kept.refunds.len);
    try desk.click(legs.at(0).child("tools").child("reverse"));
    try expect(state(&desk).drawer.said.text().len > 0);
    kept = try reversals.kept(arena.allocator(), find(&desk, rent).*);
    try equal(@as(usize, 0), kept.days.len);
    try equal(@as(usize, 1), kept.refunds.len);

    // A notice shows while the drawer goes: the next frame is the drawer's.
    state(&desk).drawer.close();
    try expect(desk.application.preferences.toasts.due() != null);
    try equal(@as(?i64, desk.now), desk.application.app().wake());
    try settle(&desk);
    try desk.click(try box(&desk, 1, "Cartão BTG"));
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("Passagens");
    const trip = try rowOf(&desk, "Passagens");
    try expect(find(&desk, trip).installed());
    try desk.click(legs.at(0).child("tools").child("reverse"));
    const drawer = &state(&desk).drawer;
    try desk.click(body.child("facts").child("year").child("years"));
    try expect(drawer.years.open);
    try desk.key(.escape);
    try expect(!drawer.years.open);
    try desk.click(body.child("facts").child("year").child("years"));
    try desk.click(option(uis.Id.root.child("years"), 1));
    try equal(@as(u16, 2027), drawer.year);
    try desk.click(legs.at(1).child("tools").child("reverse"));
    try equal(@as(usize, 2), (try reversals.kept(arena.allocator(), find(&desk, trip).*)).days.len);
    try desk.click(body.child("reversals").at(0).child("tools").child("delete"));
    try equal(@as(usize, 1), (try reversals.kept(arena.allocator(), find(&desk, trip).*)).days.len);
    drawer.year = 1999;
    try desk.draw();
    try desk.click(head.child("edit"));
    try desk.click(head.child("save"));
    try expect(!drawer.edit.editing());

    const before = book.ledger().transactions.all().len;
    try desk.click(head.child("delete"));
    try expect(state(&desk).removal.open());
    try desk.check("statement_removal", canvas.surface());
    try desk.key(.escape);
    try expect(drawer.shown != null);
    try desk.click(head.child("delete"));
    try desk.click(removal.child("actions").child("cancel"));
    try expect(!state(&desk).removal.open());
    try desk.click(head.child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try equal(before, book.ledger().transactions.all().len + 1);
    try expect(desk.application.app().wake() != null);
    try settle(&desk);
    try expect(drawer.shown == null);
}

test "in a closed month a line stays as it is and Excluir says why it can't; an entry gone closes the drawer" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(desks.tools.child("period").child("previous"));
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    // Through December: what is reversed today is refused too.
    try expect(try actions.close(book, arena.allocator(), .{ .year = 2026, .month = 12 }) == null);
    const rent = try rowOf(&desk, "Aluguel");
    try expect(desk.rect(legs.at(0).child("tools").child("delete")).w == 0);
    const placed = desk.rect(legs.at(0));
    try desk.click(legs.at(0).child("tools").child("reverse"));
    try expect(state(&desk).drawer.said.len > 0);
    // The line of what was refused is there before: the lines of the drawer stay where they were.
    try equal(placed, desk.rect(legs.at(0)));
    try desk.click(head.child("edit"));
    try expect(desk.rect(legs.at(0).child("closed")).w > 0);
    try desk.click(head.child("save"));
    try expect(state(&desk).drawer.said.len > 0);
    try desk.click(head.child("cancel"));
    try desk.click(head.child("delete"));
    try desk.click(removal.child("actions").child("delete"));
    try expect(state(&desk).removal.said.len > 0);
    try desk.key(.escape);
    try expect(try actions.close(book, arena.allocator(), null) == null);
    try expect(try actions.deleteTransaction(book, arena.allocator(), rent) == null);
    try desk.draw();
    try expect(state(&desk).drawer.shown == null);
    state(&desk).removal.ask(rent);
    try desk.draw();
    try expect(!state(&desk).removal.open());
}

test "Lançar: what is missing, then from one account into another, and a date that is none" {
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
    const sides = entry.child("sides");
    try desk.click(sides.at(0).child("side"));
    try desk.write("Nubank");
    try desk.key(.enter);
    try equal(named(&desk, "Nubank"), form.from.?);
    try desk.click(sides.at(1).child("side"));
    try desk.write("Supermercado");
    try desk.key(.enter);
    try equal(named(&desk, "Supermercado"), form.to.?);
    try desk.click(entry.child("description"));
    try desk.write("Feira");
    try desk.click(entry.child("figures").child("value_column").child("value"));
    try desk.write("12345");
    try form.day.set("31/02/2026");
    try desk.click(entry.child("actions").child("save"));
    try expect(form.open and form.said.len > 0);
    try form.day.set("01/12/2026");
    const plan = entry.child("figures").child("plan_column").child("installments");
    try desk.click(plan);
    try desk.write("x");
    try desk.click(entry.child("actions").child("save"));
    try expect(form.open and form.said.len > 0);
    try form.installments.set("0");
    try desk.click(entry.child("actions").child("save"));
    try expect(form.open);
    try form.installments.set("3");
    try desk.click(entry.child("actions").child("save"));
    try equal(before + 1, desk.application.book.?.ledger().transactions.all().len);
    try equal(@as(u16, 3), entryOf(&desk, "Feira").?.installments);
    try equal(@as(i64, 12345), entryOf(&desk, "Feira").?.amount().cents);
    try desk.click(desks.tools.child("action"));
    try std.testing.expectEqualStrings("1", form.installments.slice());
    try desk.click(entry.child("actions").child("cancel"));
    try expect(!form.open);
}

test "with no account with a statement, the statement says how to start" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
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
    try equal(@as(?ids.Id, null), state(&desk).entry.from);
}

/// The wheel goes down over the middle of `part`.
fn wheel(desk: *Desk, part: uis.Id) !void {
    const where = desk.rect(part);
    const x = where.x + @divFloor(where.w, 2);
    const y = where.y + @divFloor(where.h, 2);
    try desk.event(.{ .pointer_motion = .{ .x = x, .y = y } });
    try desk.event(.{ .scroll = .{ .dx = 0, .dy = 30 * 64, .x = x, .y = y, .modifiers = .{} } });
    try desk.draw();
}

test "behind a dialog the statement does not scroll, nor does its period move" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const entries = main.child("entries");
    try wheel(&desk, entries);
    const scrolled = state(&desk).scroll.offset;
    try expect(scrolled > 0);

    try desk.click(desks.tools.child("action"));
    try wheel(&desk, entries);
    try equal(scrolled, state(&desk).scroll.offset);
    const month = desk.application.shell.period;
    try desk.press(.right, .{ .alt = true });
    try desk.press(.down, .{ .alt = true });
    try equal(month, desk.application.shell.period);
    try equal(.statement, desk.application.shell.screen);

    // Escape closes an open list first, then Lançar.
    const form = &state(&desk).entry;
    try desk.click(entry.child("sides").at(0).child("side"));
    try expect(form.sides[0].open);
    try desk.key(.escape);
    try expect(!form.sides[0].open and form.open);
    try desk.key(.escape);
    try expect(!form.open);
    try desk.press(.right, .{ .alt = true });
    try equal(@as(u8, 1), desk.application.shell.period.month);
}

test "a line whose day goes to another year stays in the panel while it is edited" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    _ = try rowOf(&desk, "Aluguel");
    try desk.click(head.child("edit"));
    const drawer = &state(&desk).drawer;
    drawer.edit.rows.items[0].day = .{ .year = 2027, .month = 1, .day = 8 };
    try desk.draw();
    try expect(desk.rect(legs.at(0).child("memo")).w > 0);
    try desk.click(head.child("save"));
    try expect(!drawer.edit.editing());
    try expect(desk.rect(legs.at(0)).w > 0);
}

test "a line added in a year with no 29th of February is of its 28th" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    const rent = try rowOf(&desk, "Aluguel");
    const drawer = &state(&desk).drawer;
    const book = &desk.application.book.?;
    var moved = find(&desk, rent).*;
    moved.date = .{ .year = 2024, .month = 2, .day = 29 };
    moved.installments = 24;
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const parcels = try arena.allocator().dupe(model.Leg, moved.legs);
    for (parcels) |*leg| {
        leg.installment = 13;
        leg.due = .{ .year = 2025, .month = 2, .day = 28 };
    }
    moved.legs = parcels;
    try book.replica.ledger.transactions.put(moved);
    book.version +%= 1;
    try desk.draw();
    try desk.click(head.child("edit"));
    try desk.click(body.child("legs").child("top").child("add"));
    const added = drawer.edit.rows.items[drawer.edit.rows.items.len - 1].day;
    try equal(@as(i32, 2025), added.year);
    try equal(@as(u8, 28), added.day);
}

test "Lançar sent again after an answer that was lost writes the same entry" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    try desk.click(desks.tools.child("action"));
    const form = &state(&desk).entry;
    const id = form.id;
    form.from = named(&desk, "Nubank");
    form.to = named(&desk, "Supermercado");
    form.cents = 500;
    try form.description.set("Feira");
    try desk.click(entry.child("actions").child("save"));
    try equal(id, entryOf(&desk, "Feira").?.id);
    // As it would be, had the answer not come: the dialog still open.
    const count = desk.application.book.?.ledger().transactions.all().len;
    form.open = true;
    try desk.draw();
    try desk.click(entry.child("actions").child("save"));
    try equal(count, desk.application.book.?.ledger().transactions.all().len);
    try desk.click(desks.tools.child("action"));
    try expect(!ids.eql(id, form.id));
}

test "the search finds an entry by the original text of the bank, not only by its description" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.statement);
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const book = &desk.application.book.?;
    const refused = try actions.createTransaction(book, arena.allocator(), .{
        .id = ids.random(book.io),
        .name = "MERCADO 98765",
        .description = "Feira",
        .date = .{ .year = 2026, .month = 12, .day = 1 },
        .legs = &.{
            .{ .id = ids.random(book.io), .account = firstCounted(&desk), .direction = .outgoing, .amount = .of(5000) },
            .{ .id = ids.random(book.io), .account = named(&desk, "Supermercado"), .direction = .incoming, .amount = .of(5000) },
        },
        .source = .{ .random = book.io },
    });
    try expect(refused == null);
    try desk.draw();
    try desk.click(desks.tools.child("find").child("search"));
    try desk.write("98765");
    try desk.draw();
    try expect(desk.rect(rows.at(0)).w > 0);
    try expect(desk.rect(rows.at(1)).w == 0);
}
