//! A change the store of the ledger does not keep (a role that only reads, someone else's change, a server out of
//! reach): the form stays open and says why, nothing says it was done, and the ledger shows what is kept.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const strings = std.testing.expectEqualStrings;

const memory = @import("../../application/memory_ledgers.zig");
const ids = @import("domain/shared/id.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const denied = "Seu papel neste livro não permite gravar.";

/// The example in a store that keeps it, until `store.fails`.
const Setup = struct {
    desk: Desk,
    store: memory.MemoryLedgers = .{ .keeps = true },

    fn init(self: *Setup, on: shells.Screen) !void {
        self.* = .{ .desk = undefined };
        try self.desk.init(false);
        self.desk.application.book = try books.Book.attach(gpa, std.testing.io, self.store.store(), @splat(9));
        try self.desk.example(on);
    }

    fn deinit(self: *Setup) void {
        self.desk.deinit();
        self.store.deinit();
    }

    fn book(self: *Setup) *books.Book {
        return &self.desk.application.book.?;
    }

    fn transactions(self: *Setup) usize {
        return self.book().ledger().transactions.all().len;
    }

    fn named(self: *Setup, name: []const u8) ids.Id {
        for (self.book().ledger().chart.accounts.values()) |account| {
            if (std.mem.eql(u8, account.name, name)) return account.id;
        }
        return @splat(0);
    }

    /// A change the store does not keep: the ledger read again takes the place of the one on screen in the next frame.
    fn renewed(self: *Setup) !void {
        self.store.fails = error.Changed;
        var held = self.book().ledger().transactions.all()[0];
        held.id = @splat(78);
        const scratch = self.desk.keep.allocator();
        try strings("ledger.changed", (try self.book().write(scratch, &.{.{ .transaction_held = held }})).?.key);
        const reading = self.book().reading;
        try self.desk.draw();
        try expect(!ids.eql(reading, self.book().reading));
        self.store.fails = null;
    }

    /// The only notice shown; empty without one.
    fn notice(self: *Setup) []const u8 {
        const toasts = &self.desk.application.preferences.toasts;
        return if (toasts.count == 0) "" else toasts.text(toasts.count - 1);
    }
};

test "Lançar refused stays open with what was typed and why; kept once it can be" {
    var setup: Setup = undefined;
    try setup.init(.statement);
    defer setup.deinit();
    const desk = &setup.desk;
    const before = setup.transactions();
    const form = &desk.application.screens.statement.entry;
    const save = uis.Id.root.child("entry").child("card").child("actions").child("save");
    try desk.click(desks.tools.child("action"));
    try form.description.set("Feira");
    form.cents = 12345;
    form.account = setup.named("Nubank");
    form.other = setup.named("Supermercado");

    setup.store.fails = error.Denied;
    try desk.click(save);
    try expect(form.open);
    try strings(denied, form.said.text());
    try strings("Feira", form.description.slice());
    try strings("", setup.notice());
    try equal(before, setup.transactions());

    setup.store.fails = null;
    try desk.click(save);
    try expect(!form.open);
    try strings("Lançamento salvo", setup.notice());
    try equal(before + 1, setup.transactions());
}

test "in the drawer, neither what was edited, reversed nor deleted is said to be done" {
    var setup: Setup = undefined;
    try setup.init(.statement);
    defer setup.deinit();
    const desk = &setup.desk;
    const before = setup.transactions();
    const statement = &desk.application.screens.statement;
    const rows = screen.child("columns").child("main").child("entries").child("rows").child("rows");
    const panel = uis.Id.root.child("drawer").child("panel");
    const head = panel.child("head").child("actions");
    try desk.click(rows.at(0).at(4).child("edit"));
    try desk.wait(1000);
    const id = statement.drawer.shown.?;
    const title = try desk.keep.allocator().dupe(u8, setup.book().ledger().transactions.find(id).?.shown());

    setup.store.fails = error.Changed;
    try statement.drawer.edit.title.set("Outro nome");
    try desk.click(head.child("save"));
    try expect(statement.drawer.edit.editing());
    try strings("Outra pessoa alterou o livro; ele foi lido de novo.", statement.drawer.said.text());
    try strings("", setup.notice());
    try strings(title, setup.book().ledger().transactions.find(id).?.shown());
    try desk.click(head.child("cancel"));

    setup.store.fails = error.Unreachable;
    desk.application.preferences.toasts.count = 0;
    try desk.click(panel.child("body").child("content").child("legs").child("rows").at(0).child("tools").child("reverse"));
    try strings("Não foi possível falar com o servidor.", statement.drawer.said.text());
    try desk.click(head.child("delete"));
    try desk.click(uis.Id.root.child("removal").child("card").child("actions").child("delete"));
    try expect(statement.removal.open());
    try expect(statement.removal.said.len > 0);
    try strings("", setup.notice());
    try equal(before, setup.transactions());
}

test "an import refused is not finished" {
    var setup: Setup = undefined;
    try setup.init(.importing);
    defer setup.deinit();
    const desk = &setup.desk;
    const before = setup.transactions();
    const importing = &desk.application.screens.importing;
    try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
    try desk.click(screen.child("file").child("read"));
    for (importing.read.?.chosen.?.choices) |*choice| choice.category = setup.named("Supermercado");
    try desk.draw();
    setup.store.fails = error.Denied;
    try desk.click(screen.child("review").child("foot").child("import"));
    try expect(importing.done == null and importing.read != null);
    try strings(denied, setup.notice());
    try equal(before, setup.transactions());
}

test "the budget keeps the cell open; the forms of projects and accounts too" {
    var setup: Setup = undefined;
    try setup.init(.budget);
    defer setup.deinit();
    const desk = &setup.desk;
    const budgets = @import("support/budget.zig");
    setup.store.fails = error.Denied;
    try budgets.search(desk, "Aluguel");
    try desk.click(budgets.values.at(0).at(2));
    try desk.write("90");
    try desk.key(.enter);
    try expect(budgets.editing(desk) != null);
    try strings(denied, budgets.state(desk).said.text());
    try equal(@as(i64, 220000), budgets.plannedOf(desk, "Aluguel", 3));

    desk.application.shell.screen = .chart;
    desk.application.shell.search.clear();
    try desk.draw();
    try desk.draw();
    const chart = &desk.application.screens.chart;
    try desk.click(desks.tools.child("action"));
    try chart.form.name.set("Pets");
    chart.form.type = .expense;
    chart.form.parent = setup.named("Moradia");
    try desk.click(uis.Id.root.child("account").child("card").child("actions").child("save"));
    try expect(chart.form.open);
    try strings(denied, chart.form.said.text());
    try strings("", setup.notice());
    try expect(ids.eql(@splat(0), setup.named("Pets")));
}

test "Arquivar refused is a notice, and the archived projects do not open" {
    var setup: Setup = undefined;
    try setup.init(.projects);
    defer setup.deinit();
    const desk = &setup.desk;
    const projects = &desk.application.screens.projects;
    const id = projects.chosen.?;
    setup.store.fails = error.Denied;
    try desk.click(screen.child("body").child("detail").child("head").child("archive"));
    try desk.click(uis.Id.root.child("archive").child("card").child("actions").child("save"));
    try expect(!setup.book().ledger().projects.isArchived(id));
    try expect(!projects.shelf);
    try strings(denied, setup.notice());
}

test "a conflict discarded or written again that is not kept stays held, and says why" {
    var setup: Setup = undefined;
    try setup.init(.conflicts);
    defer setup.deinit();
    const desk = &setup.desk;
    const scratch = desk.keep.allocator();
    var held = setup.book().ledger().transactions.all()[0];
    held.id = @splat(77);
    _ = try setup.book().write(scratch, &.{.{ .transaction_held = held }});
    desk.application.told = setup.book().version;
    try desk.draw();
    try desk.click(screen.child("held").child("rows").child("rows").at(0));

    setup.store.fails = error.Denied;
    try desk.click(screen.child("foot").child("discard"));
    try desk.click(uis.Id.root.child("discard").child("card").child("actions").child("confirm"));
    try strings(denied, setup.notice());
    try expect(!desk.application.screens.conflicts.discard.open);
    try equal(@as(usize, 1), setup.book().replica.held.all().len);

    desk.application.preferences.toasts.count = 0;
    try desk.click(screen.child("foot").child("retry"));
    try strings(denied, setup.notice());
    try equal(@as(usize, 1), setup.book().replica.held.all().len);
}

test "with the store out of reach the ledger shown is the one before, and it is written again once it is read" {
    var setup: Setup = undefined;
    try setup.init(.statement);
    defer setup.deinit();
    const desk = &setup.desk;
    const scratch = desk.keep.allocator();
    const before = setup.transactions();
    const gone = setup.book().ledger().transactions.all()[0].id;
    setup.store.fails = error.Unreachable;
    setup.store.unreadable = error.Unreachable;

    const actions = @import("infrastructure/ui/shell/actions.zig");
    try strings("server.unreachable", (try actions.deleteTransaction(setup.book(), scratch, gone)).?.key);
    try desk.draw();
    try equal(before, setup.transactions());
    try expect(setup.book().ledger().transactions.find(gone) != null);

    setup.store.fails = null;
    setup.store.unreadable = null;
    try strings("ledger.write.again", (try actions.deleteTransaction(setup.book(), scratch, gone)).?.key);
    try desk.draw();
    try expect(try actions.deleteTransaction(setup.book(), scratch, gone) == null);
    try equal(before - 1, setup.transactions());
}

test "the drawer being edited and the project to archive outlive the ledger they were opened on" {
    var setup: Setup = undefined;
    try setup.init(.statement);
    defer setup.deinit();
    const desk = &setup.desk;
    const edit = &desk.application.screens.statement.drawer.edit;
    const rows = screen.child("columns").child("main").child("entries").child("rows").child("rows");
    const panel = uis.Id.root.child("drawer").child("panel");
    const head = panel.child("head").child("actions");
    const legs = panel.child("body").child("content").child("legs").child("rows");
    try desk.click(rows.at(0).at(4).child("edit"));
    try desk.wait(1000);
    try desk.draw();
    try edit.rows.items[0].memo.set("Vaga doze da garagem");
    try desk.click(head.child("save"));
    try expect(!edit.editing());

    const actions = @import("infrastructure/ui/shell/actions.zig");
    const scratch = desk.keep.allocator();
    try expect(try actions.close(setup.book(), scratch, .{ .year = 2026, .month = 12 }) == null);
    try desk.draw();
    try desk.click(head.child("edit"));
    try expect(edit.rows.items[0].locked);
    try setup.renewed();
    try strings("Vaga doze da garagem", edit.rows.items[0].kept().memo.?);
    try desk.draw();
    try desk.click(head.child("cancel"));

    // Taken out in the frame that shows it: what it drew is still good when the frame is laid out.
    try expect(try actions.close(setup.book(), scratch, null) == null);
    try desk.draw();
    try desk.click(head.child("edit"));
    try desk.click(legs.at(0).child("tools").child("delete"));
    try equal(@as(usize, 0), edit.rows.items.len);

    desk.application.shell.screen = .projects;
    try desk.draw();
    try desk.draw();
    const projects = &desk.application.screens.projects;
    const id = projects.chosen.?;
    try desk.click(screen.child("body").child("detail").child("head").child("archive"));
    try setup.renewed();
    try desk.draw();
    try desk.click(uis.Id.root.child("archive").child("card").child("actions").child("save"));
    try expect(setup.book().ledger().projects.isArchived(id));
    projects.archive.confirming = @splat(0);
    try desk.draw();
    try expect(projects.archive.confirming == null);
}
