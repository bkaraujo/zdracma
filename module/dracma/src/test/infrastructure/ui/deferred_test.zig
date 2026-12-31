//! What waits on the network or the database, asked through the runner (stepped by hand here): the window is drawn
//! while the answer is on its way, a dialog stays until it lands, another change meanwhile is refused, and nothing is
//! said to be done before it is kept.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const ledgers = @import("../../application/memory_ledgers.zig");
const ids = @import("domain/shared.zig").id;
const actions = @import("infrastructure/ui/shell/actions.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const busy = "Aguarde a gravação anterior terminar.";
const denied = "Seu papel neste livro não permite gravar.";

fn dialog(comptime name: []const u8, comptime button: []const u8) uis.Id {
    return uis.Id.root.child(name).child("card").child("actions").child(button);
}

/// The example in a store, and then changes through the runner.
const Setup = struct {
    desk: Desk,
    store: ledgers.MemoryLedgers = .{ .keeps = true },
    runner: runners.Runner = .{ .gpa = gpa, .io = io },

    fn init(self: *Setup, on: shells.Screen) !void {
        self.* = .{ .desk = undefined };
        try self.desk.init(false);
        self.desk.application.book = try books.Book.attach(gpa, io, self.store.store(), @splat(9));
        try self.desk.example(on);
        self.desk.application.queues.write = &self.runner;
        self.book().runner = &self.runner;
    }

    fn deinit(self: *Setup) void {
        self.runner.deinit();
        self.desk.deinit();
        self.store.deinit();
    }

    fn book(self: *Setup) *books.Book {
        return &self.desk.application.book.?;
    }

    /// The calls asked for are made, and the frames that take their answers drawn.
    fn land(self: *Setup) !void {
        while (self.runner.step()) {}
        try self.desk.draw();
        try self.desk.draw();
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

    fn notice(self: *Setup) []const u8 {
        return self.desk.notice();
    }

    fn quiet(self: *Setup) void {
        self.desk.application.preferences.toasts.count = 0;
    }
};

test "Lançar stays until the entry is kept; pressed again meanwhile it is refused; refused, it says why" {
    var setup: Setup = undefined;
    try setup.init(.statement);
    defer setup.deinit();
    const desk = &setup.desk;
    const before = setup.transactions();
    const form = &desk.application.screens.statement.entry;
    const save = dialog("entry", "save");
    try desk.click(desks.tools.child("action"));
    try form.description.set("Feira");
    form.cents = 12345;
    form.from = setup.named("Nubank");
    form.to = setup.named("Supermercado");

    try desk.click(save);
    try expect(form.open);
    try equal(before, setup.transactions());
    try strings("", setup.notice());
    try desk.click(save);
    try strings(busy, form.said.text());
    try setup.land();
    try expect(!form.open);
    try equal(before + 1, setup.transactions());
    try strings("Lançamento salvo", setup.notice());

    setup.quiet();
    setup.store.fails = error.Denied;
    try desk.click(desks.tools.child("action"));
    try form.description.set("Feira");
    form.cents = 100;
    form.from = setup.named("Nubank");
    form.to = setup.named("Supermercado");
    try desk.click(save);
    try setup.land();
    try expect(form.open);
    try strings(denied, form.said.text());
    try strings("", setup.notice());

    // Closed while on its way: what is not kept is a notice.
    try desk.click(save);
    try desk.click(dialog("entry", "cancel"));
    try setup.land();
    try strings(denied, setup.notice());
}

test "Copiar realizado and Limpar are said once the year is kept; refused, the screen says why" {
    var setup: Setup = undefined;
    try setup.init(.budget);
    defer setup.deinit();
    const desk = &setup.desk;
    const budget = &desk.application.screens.budget;
    const had = setup.book().ledger().budgets.get(2026).items.len;
    try expect(had > 0);
    setup.store.fails = error.Denied;
    try desk.click(desks.tools.child("clear"));
    try desk.click(dialog("write", "save"));
    try strings("", setup.notice());
    // Salvar meanwhile does not say it is saved.
    try desk.click(desks.tools.child("save"));
    try strings("", setup.notice());
    try setup.land();
    try strings(denied, budget.said.text());
    try strings("", setup.notice());
    try equal(had, setup.book().ledger().budgets.get(2026).items.len);

    setup.store.fails = null;
    try desk.click(desks.tools.child("clear"));
    try desk.click(dialog("write", "save"));
    try strings("", setup.notice());
    try setup.land();
    try strings("Orçamento limpo", setup.notice());
    try equal(@as(usize, 0), setup.book().ledger().budgets.get(2026).items.len);
}

test "the drawer and the removal of an entry wait for the store" {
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

    try statement.drawer.edit.title.set("Outro nome");
    try desk.click(head.child("save"));
    try expect(statement.drawer.edit.editing());
    try setup.land();
    try expect(!statement.drawer.edit.editing());
    try strings("Lançamento salvo", setup.notice());

    setup.store.fails = error.Denied;
    try desk.click(panel.child("body").child("content").child("legs").child("rows").at(0).child("tools").child("reverse"));
    try setup.land();
    try strings(denied, statement.drawer.said.text());
    setup.store.fails = null;
    try desk.click(panel.child("body").child("content").child("legs").child("rows").at(0).child("tools").child("reverse"));
    try setup.land();
    try strings("Estorno lançado", setup.notice());

    try desk.click(head.child("delete"));
    try desk.click(dialog("removal", "delete"));
    try expect(statement.removal.open());
    try setup.land();
    try expect(!statement.removal.open());
    try equal(before - 1, setup.transactions());
}

test "the forms of projects and accounts, the removal of one, the import and a cell of the budget wait too" {
    var setup: Setup = undefined;
    try setup.init(.projects);
    defer setup.deinit();
    const desk = &setup.desk;
    const app = &desk.application.screens;
    try desk.click(desks.tools.child("action"));
    try app.projects.project.name.set("Jardim");
    try desk.click(dialog("project", "save"));
    try expect(app.projects.project.open);
    try setup.land();
    try expect(!app.projects.project.open);

    try app.projects.group.create();
    try desk.draw();
    try desk.draw();
    try app.projects.group.name.set("Lazer");
    try desk.click(dialog("group", "save"));
    try expect(app.projects.group.open);
    try setup.land();
    try expect(!app.projects.group.open);

    try app.projects.item.create(app.projects.chosen.?);
    try desk.draw();
    try desk.draw();
    try app.projects.item.description.set("Grama");
    app.projects.item.account = setup.named("Supermercado");
    app.projects.item.cents = 1000;
    try desk.click(dialog("item", "save"));
    try expect(app.projects.item.open);
    try setup.land();
    try expect(!app.projects.item.open);

    desk.application.shell.screen = .chart;
    try desk.draw();
    try desk.draw();
    try desk.click(desks.tools.child("action"));
    try app.chart.form.name.set("Pets");
    app.chart.form.type = .expense;
    app.chart.form.parent = setup.named("Moradia");
    try desk.click(dialog("account", "save"));
    try expect(app.chart.form.open);
    try setup.land();
    try expect(!app.chart.form.open);
    try expect(!ids.eql(@splat(0), setup.named("Pets")));

    app.chart.removal.ask(setup.named("Pets"));
    try desk.draw();
    try desk.draw();
    try desk.click(dialog("removal", "delete"));
    try expect(app.chart.removal.account != null);
    try setup.land();
    try expect(app.chart.removal.account == null);
    try expect(ids.eql(@splat(0), setup.named("Pets")));

    desk.application.shell.screen = .importing;
    try desk.draw();
    try desk.draw();
    const importing = &app.importing;
    try importing.path.set("module/dracma/src/test/fixtures/flash-statement-2026-10.csv");
    try desk.click(screen.child("file").child("read"));
    // Read off the thread of the window: nothing to review until it lands.
    try expect(importing.read == null);
    try setup.land();
    for (importing.read.?.chosen.?.choices) |*choice| choice.category = setup.named("Supermercado");
    try desk.draw();
    setup.store.fails = error.Denied;
    try desk.click(screen.child("review").child("foot").child("import"));
    try setup.land();
    try expect(importing.done == null and importing.read != null);
    setup.store.fails = null;
    try desk.click(screen.child("review").child("foot").child("import"));
    try expect(importing.done == null);
    try setup.land();
    try expect(importing.done != null);
}

test "a book on the runner reads again what was not kept, and says when it cannot" {
    var store: ledgers.MemoryLedgers = .{};
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const scratch = arena.allocator();
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };

    store.fails = error.Changed;
    store.unreadable = error.Unreachable;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    try expect(book.writing());
    try strings("ledger.write.busy", (try actions.createAccount(&book, scratch, spec)).?.key);
    try expect(book.take(book.sent) == null);
    try expect(runner.step());
    try expect(runner.drain());
    try expect(book.take(book.sent + 1) == null);
    try strings("server.unreachable", book.take(book.sent).?.refusal.?.key);

    // Not read yet: the next change only reads it.
    store.unreadable = null;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("ledger.write.again", book.take(book.sent).?.refusal.?.key);
    book.renew();

    store.fails = error.Denied;
    store.unreadable = error.Unreachable;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("ledger.write.denied", book.take(book.sent).?.refusal.?.key);

    store.unreadable = error.Expired;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("access.session.expired", book.take(book.sent).?.refusal.?.key);
    try expect(book.expired);

    // Asked and never taken: dropped with the runner.
    store.fails = null;
    store.unreadable = null;
    try expect(try actions.createAccount(&book, scratch, spec) == null);
}

/// A facade that answers a text, or nothing to keep it in.
const Echo = struct {
    fn call(_: Echo, _: Allocator, args: Args) Said {
        return .{ .text = args.text };
    }

    const Args = struct { text: []const u8, password: []const u8 = "" };
    const Said = struct { text: []const u8 };
    const Asking = runners.Ask(Echo, Args, Said, call);
};

test "a question asked at once or on the runner; one dropped, or with no memory for its answer, is not taken" {
    var asking: Echo.Asking = .init(gpa);
    defer asking.deinit();
    const password = "segredo".*;
    try asking.ask(null, .{}, .{ .text = "um", .password = &password });
    try strings("um", asking.take().?.result.text);
    try expect(asking.take() == null);

    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    try asking.ask(&runner, .{}, .{ .text = "dois" });
    // Nothing more while it is on its way.
    try asking.ask(&runner, .{}, .{ .text = "três" });
    asking.drop();
    try asking.ask(&runner, .{}, .{ .text = "quatro" });
    while (runner.step()) {}
    try expect(runner.drain());
    try expect(!runner.drain());
    try strings("quatro", asking.take().?.result.text);

    var short: std.testing.FailingAllocator = .init(gpa, .{});
    var scarce: Echo.Asking = .init(short.allocator());
    defer scarce.deinit();
    const long: [8192]u8 = @splat('y');
    try scarce.ask(&runner, .{}, .{ .text = &long });
    short.fail_index = short.alloc_index;
    short.resize_fail_index = short.resize_index;
    while (runner.step()) {}
    _ = runner.drain();
    try expect(scarce.take() == null);
}

test "a runner with a thread works in order and wakes the window" {
    var woken: std.atomic.Value(u32) = .init(0);

    const concurrency = @import("commons/concurrency.zig");
    var pool = try concurrency.ThreadPool.init(gpa, io, .{ .size = 1 });
    try pool.start();
    var runner: runners.Runner = .{ .gpa = gpa, .io = io, .pool = &pool, .wake = .{ .context = &woken, .wake_fn = count } };
    var asking: Echo.Asking = .init(gpa);
    defer asking.deinit();
    try asking.ask(&runner, .{}, .{ .text = "fio" });
    pool.deinit();
    runner.pool = null;
    try equal(@as(u32, 1), woken.load(.seq_cst));
    try expect(runner.drain());
    try strings("fio", asking.take().?.result.text);
    runner.deinit();
}

fn count(context: *anyopaque) void {
    const woken: *std.atomic.Value(u32) = @ptrCast(@alignCast(context));
    _ = woken.fetchAdd(1, .seq_cst);
}

test "what a job keeps of a refusal does not point into the frame that made it" {
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var text = "conta".*;

    const Refusal = @import("domain/shared.zig").refusal.Refusal;
    const refused = Refusal.rule("x.y").with("name", .{ .text = &text }).with("count", .{ .plain = 2 });

    const copies = @import("infrastructure/ui/shell/copy.zig");
    const copy = try copies.deep(arena.allocator(), refused);
    text[0] = 'X';
    try strings("conta", copy.params[0].text);
    try equal(@as(u32, 2), copy.params[1].plain);
}

test "a ledger is read while Escolher livro stays on the window; one that is not read says so" {
    const memory = @import("../../application/memory_access.zig");
    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var directory: memory.MemoryAccess = .{};
    var store: ledgers.MemoryLedgers = .{};
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = directory.directory() } };
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    var gate: gates.Gate = .init(gpa, local.facade());
    defer gate.deinit();
    defer runner.deinit();
    gate.runner = &runner;
    desk.application.gate = &gate;
    desk.application.queues.write = &runner;
    desk.application.library = .{ .gpa = gpa, .io = io, .store = store.store() };
    try desk.draw();
    try desk.draw();

    const window = uis.Id.root.child("access");
    const sign_in = window.child("column").child("sign_in");
    const main = window.child("scroll").child("inner");
    try desk.click(sign_in.child("login").child("field"));
    try desk.write("52998224725");
    try desk.click(sign_in.child("password").child("field"));
    try desk.write("segredo123");
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.sign_in, gate.phase);
    // Pressed again while it is on its way.
    try desk.click(sign_in.child("enter"));
    while (runner.step()) {}
    try desk.draw();
    try equal(gates.Phase.choose, gate.phase);
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();

    const first = main.child("ledgers").at(0);
    store.unreadable = error.Unreachable;
    try desk.click(first);
    try expect(desk.application.book == null);
    try expect(desk.rect(main).w > 0);
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try equal(gates.Phase.choose, gate.phase);

    store.unreadable = null;
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try desk.click(first);
    try desk.draw();
    while (runner.step()) {}
    try desk.draw();
    try expect(desk.application.book != null);
    try expect(desk.rect(desks.shell).w > 0);

    // A change on its way is waited for before the book is closed; a ledger read that nobody took is closed.
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };
    try expect(try actions.createAccount(&desk.application.book.?, desk.keep.allocator(), spec) == null);
    gate.choose();
    try desk.draw();
    try expect(desk.application.book != null);
    while (runner.step()) {}
    try desk.draw();
    try desk.draw();
    try expect(desk.application.book == null);
    while (runner.step()) {}
    try desk.draw();
    try desk.click(first);
    gate.choose();
    while (runner.step()) {}
    try desk.draw();
    try expect(desk.application.book == null);
}

test "a change that cannot be handed to the runner is not made" {
    var store: ledgers.MemoryLedgers = .{};
    var short: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var runner: runners.Runner = .{ .gpa = short.allocator(), .io = io };
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };
    try std.testing.expectError(error.OutOfMemory, actions.createAccount(&book, arena.allocator(), spec));
    book.unread = true;
    try std.testing.expectError(error.OutOfMemory, actions.createAccount(&book, arena.allocator(), spec));
    try expect(!book.writing());
}

test "someone else's change, read again, is said to be read" {
    var store: ledgers.MemoryLedgers = .{ .fails = error.Changed };
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const spec: @import("domain/ledger/chart_edit.zig").CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };
    try expect(try actions.createAccount(&book, arena.allocator(), spec) == null);
    while (runner.step()) {}
    _ = runner.drain();
    try strings("ledger.changed", book.take(book.sent).?.refusal.?.key);
}

test "the example asked twice is refused while the first is on its way" {
    var store: ledgers.MemoryLedgers = .{};
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    defer runner.deinit();
    var book = try books.Book.attach(gpa, io, store.store(), @splat(9));
    defer book.close();
    book.runner = &runner;
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    const day: @import("domain/shared.zig").date.Date = .{ .year = 2026, .month = 12, .day = 15 };

    const samples = @import("infrastructure/ui/shell/sample.zig");
    try samples.fill(&book, arena.allocator(), day);
    try std.testing.expectError(error.Refused, samples.fill(&book, arena.allocator(), day));
}

test "a project or a removal refused says why; the gate takes what lands on whatever it shows" {
    var setup: Setup = undefined;
    try setup.init(.projects);
    defer setup.deinit();
    const desk = &setup.desk;
    const app = &desk.application.screens;
    setup.store.fails = error.Denied;
    try desk.click(desks.tools.child("action"));
    try app.projects.project.name.set("Jardim");
    try desk.click(dialog("project", "save"));
    try setup.land();
    try expect(app.projects.project.open);
    try strings(denied, app.projects.project.said.text());
    try desk.click(dialog("project", "cancel"));

    setup.store.fails = error.Denied;
    desk.application.shell.screen = .statement;
    try desk.draw();
    try desk.draw();
    const statement = &app.statement;
    statement.removal.ask(setup.book().ledger().transactions.all()[0].id);
    try desk.draw();
    try desk.draw();
    try desk.click(dialog("removal", "delete"));
    try setup.land();
    try expect(statement.removal.open());
    try strings(denied, statement.removal.said.text());
}

test "a prefix of the import stays in its dialog until it is kept, or deleted; refused, it says why" {
    var setup: Setup = undefined;
    try setup.init(.importing);
    defer setup.deinit();
    const desk = &setup.desk;
    const tab = &desk.application.screens.importing.prefixes;
    const new = desks.content.child("prefixes").child("tools").child("new");
    try desk.click(desks.content.child("tabs").at(1));
    try desk.click(new);
    try tab.form.prefix.set("posto");
    try tab.form.note.set("Carro");
    try desk.click(dialog("prefix", "save"));
    try expect(tab.form.open);
    try equal(@as(usize, 0), setup.book().ledger().rules.map.count());
    try setup.land();
    try expect(!tab.form.open);
    try strings("Prefixo criado", setup.notice());

    const id = setup.book().ledger().rules.map.keys()[0];
    setup.store.fails = error.Denied;
    tab.removal.ask(id);
    try desk.draw();
    try desk.draw();
    try desk.click(dialog("prefix_removal", "delete"));
    try setup.land();
    try strings(denied, tab.removal.said.text());
    setup.store.fails = null;
    try desk.click(dialog("prefix_removal", "delete"));
    try expect(tab.removal.prefix != null);
    try setup.land();
    try expect(tab.removal.prefix == null);
    try strings("Prefixo excluído", setup.notice());

    // Closed while on its way: what is not kept is a notice.
    setup.quiet();
    setup.store.fails = error.Denied;
    try desk.click(new);
    try tab.form.prefix.set("posto");
    try tab.form.note.set("Carro");
    try desk.click(dialog("prefix", "save"));
    try desk.click(dialog("prefix", "cancel"));
    try setup.land();
    try strings(denied, setup.notice());
}

test "a name saved lands on whatever ledger the gate has then, and a ledger read for nobody is closed" {
    const memory = @import("../../application/memory_access.zig");
    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    const members = @import("infrastructure/ui/screens/access/members.zig");
    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var directory: memory.MemoryAccess = .{};
    var store: ledgers.MemoryLedgers = .{};
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = directory.directory() } };
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    var short: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var full: runners.Runner = .{ .gpa = short.allocator(), .io = io };
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    var gate: gates.Gate = .init(gpa, local.facade());
    defer gate.deinit();
    defer runner.deinit();
    const application = &desk.application;
    application.gate = &gate;
    application.library = .{ .gpa = gpa, .io = io, .store = store.store() };
    try desk.draw();
    const here: gates.Here = .{
        .ui = &application.ui,
        .theme = &application.theme,
        .scratch = desk.keep.allocator(),
        .catalog = null,
        .toasts = &application.preferences.toasts,
        .now = 0,
    };
    try members.renamed(&gate, here, @splat(1), "Outro", null);
    gate.ledger = .{ .id = @splat(2), .role = .owner };
    try members.renamed(&gate, here, @splat(1), "Outro", null);
    try strings("", gate.ledger.?.name.text());

    // Read for one ledger, another is wanted: what was read is closed, and a ledger that cannot be asked for says so.
    gate.phase = .open;
    application.loaded = .{ .id = @splat(3), .book = books.Book.attach(gpa, io, store.store(), @splat(3)) };
    application.queues.write = &runner;
    try desk.draw();
    while (runner.step()) {}
    try desk.draw();
    application.loaded = .{ .id = @splat(4), .book = error.Unreachable };
    gate.ledger = .{ .id = @splat(7), .role = .owner };
    gate.phase = .open;
    try desk.draw();
    while (runner.step()) {}
    try desk.draw();
    application.queues.write = &full;
    gate.ledger = .{ .id = @splat(5), .role = .owner };
    gate.phase = .open;
    try desk.draw();
    try desk.draw();

    // Open, and no ledger: nothing is read.
    gate.ledger = .{ .id = @splat(6), .role = .owner };
    application.queues.write = &runner;
    gate.phase = .open;
    try desk.draw();
}
