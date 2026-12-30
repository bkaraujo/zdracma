//! F5 reads again what the window shows: the ledger where it is kept, the lists of Escolher livro and the health in
//! Administração. The notice comes once it was read; what could not be read stays as it was.
const std = @import("std");
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;
const strings = std.testing.expectEqualStrings;

const ledgers = @import("../../application/memory_ledgers.zig");
const chart_edit = @import("domain/ledger/chart_edit.zig");
const refusals = @import("domain/shared/refusal.zig");
const actions = @import("infrastructure/ui/shell/actions.zig");
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const reloaded = "Dados atualizados";
const spec: chart_edit.CreateSpec = .{ .id = @splat(20), .name = "Banco", .parent = ledgers.roots[0], .type = .bank };

/// A ledger in a store that others write too, on Início.
const Setup = struct {
    desk: Desk,
    store: ledgers.MemoryLedgers = .{ .keeps = true },
    runner: runners.Runner = .{ .gpa = gpa, .io = io },

    fn init(self: *Setup) !void {
        self.* = .{ .desk = undefined };
        try self.desk.init(false);
        self.desk.application.book = try books.Book.attach(gpa, io, self.store.store(), @splat(9));
        try self.desk.example(.home);
    }

    fn deinit(self: *Setup) void {
        self.runner.deinit();
        self.desk.deinit();
        self.store.deinit();
    }

    fn book(self: *Setup) *books.Book {
        return &self.desk.application.book.?;
    }

    fn deferred(self: *Setup) void {
        self.desk.application.queues.write = &self.runner;
        self.book().runner = &self.runner;
    }

    /// Another device creates the account of `spec`.
    fn elsewhere(self: *Setup) !void {
        var other = try books.Book.attach(gpa, io, self.store.store(), @splat(9));
        defer other.close();
        try expect(try actions.createAccount(&other, self.desk.keep.allocator(), spec) == null);
    }

    fn land(self: *Setup) !void {
        while (self.runner.step()) {}
        try self.desk.draw();
        try self.desk.draw();
    }

    fn has(self: *Setup) bool {
        return self.book().ledger().chart.find(spec.id) != null;
    }
};

fn notice(desk: *Desk) []const u8 {
    const toasts = &desk.application.preferences.toasts;
    return if (toasts.count == 0) "" else toasts.text(toasts.count - 1);
}

test "F5 shows what another device changed, at once without a runner" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    try setup.elsewhere();
    try setup.desk.draw();
    try expect(!setup.has());
    try setup.desk.key(.f5);
    try expect(setup.has());
    try strings(reloaded, notice(&setup.desk));
}

test "F5 on the runner: said when it lands, asked once, and a change meanwhile is refused" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    setup.deferred();
    try setup.elsewhere();
    const loads = setup.store.loads;
    try setup.desk.key(.f5);
    try setup.desk.key(.f5);
    try strings("", notice(&setup.desk));
    try strings("ledger.write.busy", (try actions.createAccount(setup.book(), setup.desk.keep.allocator(), spec)).?.key);
    try setup.land();
    try equal(loads + 1, setup.store.loads);
    try expect(setup.has());
    try strings(reloaded, notice(&setup.desk));
    try expect(!setup.book().writing());
}

test "F5 that cannot read keeps the ledger there was and says why; a session that ended is told to the gate" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    setup.deferred();
    const accounts = setup.book().ledger().chart.accounts.count();
    const cases = [_]struct { anyerror, []const u8 }{
        .{ error.Broken, "Não foi possível recarregar os dados." },
        .{ error.Unreachable, "" },
        .{ error.Expired, "" },
    };
    for (cases) |case| {
        setup.desk.application.preferences.toasts.count = 0;
        setup.store.unreadable = case[0];
        try setup.desk.key(.f5);
        try setup.land();
        if (case[1].len > 0) try strings(case[1], notice(&setup.desk));
        try equal(@as(usize, 1), setup.desk.application.preferences.toasts.count);
        try equal(accounts, setup.book().ledger().chart.accounts.count());
        try expect(!setup.book().unread and !setup.book().writing());
        try equal(case[0] == error.Expired, setup.book().expired);
    }
}

test "F5 after a change in doubt says whether it was kept" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    const book = setup.book();
    setup.store.lost = error.Unreachable;
    setup.store.unreadable = error.Unreachable;
    try expect(try actions.createAccount(book, setup.desk.keep.allocator(), spec) != null);
    try expect(book.unread and book.doubt != null);
    // The ledger put back waits for the frame that takes its place.
    try book.reload();
    try expect(book.unread);
    book.renew();

    setup.store.lost = null;
    setup.store.unreadable = null;
    try book.reload();
    try strings("ledger.write.saved", book.take(book.sent).?.refusal.?.key);
    try expect(!book.unread and book.doubt == null);
    book.renew();
    try expect(setup.has());
}

test "F5 that cannot be handed to the runner leaves the book free" {
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    var short: std.testing.FailingAllocator = .init(gpa, .{ .fail_index = 0 });
    var full: runners.Runner = .{ .gpa = short.allocator(), .io = io };
    setup.book().runner = &full;
    try std.testing.expectError(error.OutOfMemory, setup.book().reload());
    try expect(!setup.book().writing());
}

test "F5 on the book of this device says it is up to date; without a book, nothing; held, it is one press" {
    var desk: Desk = undefined;
    try desk.init(true);
    defer desk.deinit();
    try desk.example(.home);
    try desk.event(.{ .key = .{ .key = .f5, .pressed = true, .repeat = true } });
    try desk.draw();
    try strings("", notice(&desk));
    try desk.key(.f5);
    try strings(reloaded, notice(&desk));

    var bare: Desk = undefined;
    try bare.init(false);
    defer bare.deinit();
    try bare.key(.f5);
    try strings("", notice(&bare));
}

test "F5 at the gate: nothing on Entrar; on Escolher livro the lists are read, and said when they were" {
    const memory = @import("../../application/memory_access.zig");
    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    const uis = @import("infrastructure/ui/toolkit/ui.zig");
    var directory: memory.MemoryAccess = .{};
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = directory.directory() } };
    var runner: runners.Runner = .{ .gpa = gpa, .io = io };
    var desk: Desk = undefined;
    try desk.init(false);
    defer desk.deinit();
    var gate: gates.Gate = .init(gpa, local.facade());
    defer gate.deinit();
    defer runner.deinit();
    desk.application.gate = &gate;
    try desk.draw();
    try desk.draw();
    try desk.key(.f5);
    try strings("", notice(&desk));

    const sign_in = uis.Id.root.child("access").child("column").child("sign_in");
    try desk.click(sign_in.child("login").child("field"));
    try desk.write("52998224725");
    try desk.click(sign_in.child("password").child("field"));
    try desk.write("segredo123");
    try desk.click(sign_in.child("enter"));
    try equal(gates.Phase.choose, gate.phase);
    desk.application.preferences.toasts.count = 0;
    gate.reads = &runner;
    try desk.key(.f5);
    try expect(gate.reading.waiting);
    try strings("", notice(&desk));
    while (runner.step()) {}
    _ = runner.drain();
    try desk.draw();
    try strings(reloaded, notice(&desk));
    try expect(!gate.lists.asked);

    // The screen itself says they could not be read.
    desk.application.preferences.toasts.count = 0;
    directory.fail_lists = true;
    try desk.key(.f5);
    while (runner.step()) {}
    _ = runner.drain();
    try desk.draw();
    try expect(gate.lists.failed);
    try strings("", notice(&desk));
}

/// The pause of a server, as the test says it.
const Pause = struct {
    var refuse: ?refusals.Refusal = null;
    var asked: u32 = 0;

    fn ask(_: *anyopaque) ?refusals.Refusal {
        asked += 1;
        return refuse;
    }
};

test "in the client mode F5 waits for the word of the server: read again, told to wait, or back to Entrar" {
    const memory = @import("../../application/memory_access.zig");
    const gates = @import("infrastructure/ui/screens/access/gate.zig");
    const locals = @import("infrastructure/ui/screens/facade/local/local_access_facade.zig");
    var directory: memory.MemoryAccess = .{};
    var local: locals.LocalAccessFacade = .{ .use_case = .{ .directory = directory.directory() } };
    var setup: Setup = undefined;
    try setup.init();
    defer setup.deinit();
    try expect(local.facade().reload() == null);
    var facade = local.facade();
    facade.reload_fn = Pause.ask;
    var gate: gates.Gate = .init(gpa, facade);
    defer gate.deinit();
    // Casa open, as Escolher livro leaves it.
    gate.phase = .open;
    gate.ledger = .{ .id = @splat(9), .role = .owner };
    setup.desk.application.gate = &gate;
    try setup.desk.draw();
    const toasts = &setup.desk.application.preferences.toasts;
    toasts.count = 0;
    Pause.refuse = null;
    Pause.asked = 0;
    const loads = setup.store.loads;
    try setup.desk.key(.f5);
    try equal(@as(u32, 1), Pause.asked);
    try equal(loads + 1, setup.store.loads);
    try strings(reloaded, notice(&setup.desk));

    Pause.refuse = @import("domain/access/reload.zig").wait(3_200);
    try setup.desk.key(.f5);
    try equal(loads + 1, setup.store.loads);
    try strings("Aguarde 4 s para recarregar de novo.", notice(&setup.desk));

    // On the runner, one question at a time, and nothing is read before its answer.
    Pause.refuse = null;
    gate.runner = &setup.runner;
    setup.desk.application.queues.write = &setup.runner;
    try setup.desk.key(.f5);
    try setup.desk.key(.f5);
    try equal(loads + 1, setup.store.loads);
    try setup.land();
    try equal(@as(u32, 3), Pause.asked);
    try equal(loads + 2, setup.store.loads);
    gate.runner = null;

    Pause.refuse = refusals.Refusal.rule(gates.expired_key);
    try setup.desk.key(.f5);
    try expect(gate.lists.expired);
    try equal(loads + 2, setup.store.loads);
    // At Entrar, nothing to read.
    gate.phase = .sign_in;
    try setup.desk.key(.f5);
    try equal(@as(u32, 4), Pause.asked);
}
