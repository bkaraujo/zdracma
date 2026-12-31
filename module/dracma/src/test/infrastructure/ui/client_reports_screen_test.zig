//! The screens of the reports in the client mode: drawn with what the server computes, asked on a queue of the runner
//! (stepped by hand here) through a facade that computes on the same ledger, refuses or says the session ended.
const std = @import("std");
const Allocator = std.mem.Allocator;
const equal = std.testing.expectEqual;
const expect = std.testing.expect;
const gpa = std.testing.allocator;
const io = std.testing.io;

const ledgers = @import("../../application/memory_ledgers.zig");
const facades = @import("application/ports/report_facade.zig");
const Id = @import("domain/shared.zig").id.Id;
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const shells = @import("infrastructure/ui/shell/shell.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const desks = @import("support/desk.zig");
const Desk = desks.Desk;

const screen = desks.content.child("screen");
const waiting = screen.child("waiting");
const detail = screen.child("detail");
const close = detail.child("head").child("close");

/// What the server would answer: the report of the ledger of `book`, a refusal, or a session that ended.
const Server = struct {
    book: *books.Book,
    mode: enum { ready, refused, expired } = .ready,
    /// The server has no such entry.
    lost: bool = false,
    asked: u32 = 0,
    /// Whether the last one asked was already on the screen.
    again: bool = false,

    fn facade(self: *Server) facades.ReportFacade {
        return .{ .context = self, .read_fn = read };
    }

    fn read(context: *anyopaque, scratch: Allocator, _: Id, wanted: facades.Asked) facades.Answer {
        const self: *Server = @ptrCast(@alignCast(context));
        self.asked += 1;
        self.again = wanted.again;
        const request = wanted.request;

        if (self.lost and request == .entry) return .{ .report = .{ .entry = null } };
        const remotes = @import("infrastructure/http/client/remote.zig");

        const reports = @import("application/usecases/screen_reports_use_case.zig");
        return switch (self.mode) {
            .ready => .{ .report = reports.answer(self.book.ledger(), scratch, request) catch return .expired },
            .refused => .{ .refused = remotes.failed_refusal },
            .expired => .expired,
        };
    }
};

/// The example on the Extrato, then the reports asked of a server, on the queue of the reads or else of the changes.
const Setup = struct {
    desk: Desk,
    store: ledgers.MemoryLedgers = .{ .keeps = true },
    runner: runners.Runner = .{ .gpa = gpa, .io = io },
    server: Server,

    fn init(self: *Setup, queue: enum { read, write }) !void {
        self.* = .{ .desk = undefined, .server = undefined };
        try self.desk.init(false);
        self.desk.application.book = try books.Book.attach(gpa, io, self.store.store(), @splat(9));
        try self.desk.example(.statement);
        self.server = .{ .book = &self.desk.application.book.? };
        const facade = self.server.facade();
        self.desk.application.library = .{ .gpa = gpa, .io = io, .store = self.store.store(), .reports = facade };
        switch (queue) {
            .read => self.desk.application.queues.read = &self.runner,
            .write => self.desk.application.queues.write = &self.runner,
        }
    }

    fn deinit(self: *Setup) void {
        self.runner.deinit();
        self.desk.deinit();
        self.store.deinit();
    }

    /// The calls asked for are made, and the frames that take their answers drawn.
    fn land(self: *Setup) !void {
        while (self.runner.step()) {}
        try self.desk.draw();
        try self.desk.draw();
    }

    /// On `on`, which waits for its report until it lands.
    fn open(self: *Setup, on: shells.Screen) !void {
        try self.desk.visit(on);
        try self.shows(waiting);
        try self.land();
    }

    fn shows(self: *Setup, id: uis.Id) !void {
        try expect(self.desk.rect(id).w > 0);
    }

    fn lacks(self: *Setup, id: uis.Id) !void {
        try equal(@as(i32, 0), self.desk.rect(id).w);
    }

    fn notices(self: *Setup) usize {
        return self.desk.application.preferences.toasts.count;
    }
};

const evolution_value = screen.child("grid").child("body").child("values").at(6).at(11);
const worth_value = screen.child("main").child("grid").child("body").child("values").at(0).at(11);

test "client mode: each report screen says it is loading, then draws what the server computed, and asks it once" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;

    try setup.open(.home);
    try setup.lacks(waiting);
    try setup.shows(screen.child("summary"));
    const once = setup.server.asked;
    try desk.draw();
    try equal(once, setup.server.asked);
    // A notice with nothing written asks nothing.
    desk.application.book.?.say("Exportado");
    try desk.draw();
    try desk.draw();
    try equal(once, setup.server.asked);
    try std.testing.expectEqualStrings("Exportado", desk.notice());
    // Another period is another report: there is none of it until it lands.
    desk.application.screens.start.span = .year;
    try desk.draw();
    try setup.shows(waiting);
    try setup.land();
    try setup.shows(screen.child("summary"));

    try setup.open(.evolution);
    try setup.shows(screen.child("grid"));
    // A value of an account the report no longer lists has no panel.
    desk.application.screens.evolution.memory = .{ .account = @splat(9), .column = 0 };
    try desk.draw();
    try setup.lacks(detail);
    // Fechar also closes the panel that is still loading.
    try desk.click(evolution_value);
    try desk.click(close);
    try expect(desk.application.screens.evolution.memory == null);
    try desk.click(evolution_value);
    try setup.shows(detail.child("waiting"));
    try setup.land();
    try setup.lacks(detail.child("waiting"));
    try setup.shows(detail.child("entries"));

    try setup.open(.net_worth);
    try setup.shows(screen.child("main"));
    desk.application.screens.net_worth.memory = .{ .account = @splat(9), .column = 0 };
    try desk.draw();
    try desk.click(close);
    try expect(desk.application.screens.net_worth.memory == null);
    try desk.click(worth_value);
    try setup.shows(detail.child("waiting"));
    try setup.land();
    try setup.shows(detail.child("entries"));

    try setup.open(.budget);
    try setup.shows(screen.child("figures"));

    // Opened again, the report there was stays while it is read again.
    const before = setup.server.asked;
    try desk.visit(.home);
    try setup.lacks(waiting);
    try setup.shows(screen.child("summary"));
    try setup.land();
    try equal(before + 1, setup.server.asked);
}

test "client mode: a report refused says so in a notice and in its place; a session ended goes to Entrar" {
    var setup: Setup = undefined;
    try setup.init(.write);
    defer setup.deinit();
    const desk = &setup.desk;

    setup.server.mode = .refused;
    try setup.open(.home);
    try setup.shows(waiting);
    try equal(@as(usize, 1), setup.notices());

    setup.server.mode = .ready;
    try setup.open(.evolution);
    setup.server.mode = .refused;
    try desk.click(evolution_value);
    try setup.land();
    try setup.shows(detail.child("waiting"));
    try equal(@as(usize, 2), setup.notices());

    setup.server.mode = .ready;
    try setup.open(.net_worth);
    setup.server.mode = .refused;
    try desk.click(worth_value);
    try setup.land();
    try setup.shows(detail.child("waiting"));

    setup.server.mode = .expired;
    try setup.open(.budget);
    try expect(setup.desk.application.book.?.expired);
}

const rows_of_statement = screen.child("columns").child("main").child("entries").child("rows").child("rows");

test "client mode: a change kept draws the screen again as it is, never loading, and tells what was already there" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;
    const book = &desk.application.book.?;
    try setup.open(.evolution);
    try expect(!setup.server.again);
    try desk.click(evolution_value);
    try setup.land();
    try expect(!setup.server.again);

    // What landing a change kept by the server does: the ledger with it takes the place of the one there was.
    const before = setup.server.asked;
    book.pending = try setup.store.store().load(gpa, book.ledger().id);
    try desk.draw();
    try setup.lacks(waiting);
    try setup.lacks(detail.child("waiting"));
    try setup.shows(screen.child("grid"));
    try setup.shows(detail.child("entries"));
    try setup.land();
    try equal(before + 2, setup.server.asked);
    try expect(setup.server.again);

    // The Extrato, with the accounts checked.
    try desk.visit(.statement);
    try setup.land();
    book.pending = try setup.store.store().load(gpa, book.ledger().id);
    try desk.draw();
    try setup.lacks(waiting);
    try setup.land();
    try expect(setup.server.again);
}

const panel = uis.Id.root.child("drawer").child("panel");
const legs_body = panel.child("body").child("content");

test "standalone mode: a change kept is worked out on the ledger in memory, and only F5 or another opening reads again" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;
    const book = &desk.application.book.?;
    desk.application.library.?.reports.?.kept_here = true;
    try setup.open(.evolution);
    const before = setup.server.asked;

    book.pending = try setup.store.store().load(gpa, book.ledger().id);
    book.version += 1;
    try desk.draw();
    try setup.shows(screen.child("grid"));
    try setup.land();
    try equal(before, setup.server.asked);

    book.pending = try setup.store.store().load(gpa, book.ledger().id);
    try desk.draw();
    try setup.lacks(waiting);
    try setup.land();
    try equal(before + 1, setup.server.asked);

    try setup.open(.home);
    try equal(before + 2, setup.server.asked);
}

/// The first entry of the Extrato opened, its drawer landed.
fn drawn(setup: *Setup) !void {
    try setup.desk.visit(.statement);
    try setup.land();
    try setup.desk.click(rows_of_statement.at(0));
    try setup.shows(panel.child("waiting"));
    try setup.land();
    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    try setup.desk.wait(drawers.coming + 40);
}

test "client mode: Extrato, Parcelamentos, Plano de contas and Projetos wait for what the server computes, then draw it" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;

    for ([_]shells.Screen{ .installments, .chart, .projects, .statement }) |each| {
        try desk.visit(each);
        try setup.land();
        try setup.lacks(waiting);
    }
    // Another month is another report.
    for ([_]shells.Screen{ .statement, .installments }) |each| {
        try desk.visit(each);
        try setup.land();
        desk.application.shell.period.month = if (desk.application.shell.period.month == 1) 2 else 1;
        try desk.draw();
        try setup.shows(waiting);
        try setup.land();
        try setup.lacks(waiting);
    }
    // The project chosen is asked of the server too.
    try desk.visit(.projects);
    try setup.land();
    const projects = &desk.application.screens.projects;
    projects.chosen = null;
    projects.one.asking.drop();
    projects.one.asked = null;
    projects.one.held = null;
    try desk.draw();
    try setup.shows(screen.child("body").child("waiting"));
    try setup.land();
    try setup.lacks(screen.child("body").child("waiting"));
    // Arquivar waits for the balance; one that is no longer there closes the dialog.
    projects.archive.confirming = @splat(9);
    try desk.draw();
    try setup.land();
    try expect(projects.archive.confirming == null);
    // A project gone is chosen no more.
    projects.chosen = @splat(9);
    try desk.draw();
    try setup.land();
    try expect(projects.chosen == null or !std.mem.eql(u8, &projects.chosen.?, &@as(Id, @splat(9))));
}

test "client mode: the drawer waits for the entry, and leaves what is older than the ledger alone" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;
    const statement = &desk.application.screens.statement;
    try drawn(&setup);
    try setup.shows(legs_body.child("legs"));
    try setup.lacks(panel.child("waiting"));

    // Estornar, then take it back on a report older than the ledger: nothing is left to take.
    const book = &desk.application.book.?;
    const id = statement.drawer.shown.?;
    const rows = legs_body.child("legs").child("rows");
    try desk.click(rows.at(0).child("tools").child("reverse"));
    try setup.land();
    var found = book.replica.ledger.transactions.find(id).?.*;
    var kept: std.ArrayList(@import("domain/ledger.zig").transaction.Leg) = .empty;
    for (found.legs) |leg| {
        if (leg.kind == .purchase) try kept.append(desk.keep.allocator(), leg);
    }
    found.legs = kept.items;
    try book.replica.ledger.transactions.put(found);
    const before = book.version;
    try desk.click(legs_body.child("reversals").at(0).child("tools").child("delete"));
    try equal(before, book.version);

    // Gone from the ledger, but not yet from the report: a click opens nothing.
    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    statement.drawer.close();
    try desk.draw();
    try desk.wait(drawers.going + 40);
    try expect(statement.drawer.shown == null);
    const listed = statement.report.value.statement.lines[0].transaction;
    book.replica.ledger.transactions.remove(listed);
    try desk.click(rows_of_statement.at(0));
    try expect(statement.drawer.shown == null);
}

test "client mode: an entry the server no longer has closes the drawer, and one on its way can be closed" {
    var setup: Setup = undefined;
    try setup.init(.read);
    defer setup.deinit();
    const desk = &setup.desk;
    const statement = &desk.application.screens.statement;
    try desk.visit(.statement);
    try setup.land();
    setup.server.lost = true;
    try desk.click(rows_of_statement.at(0));
    try setup.land();
    try expect(statement.drawer.shown == null);

    try desk.click(rows_of_statement.at(1));
    const drawers = @import("infrastructure/ui/screens/dialog/statement_drawer.zig");
    try desk.wait(drawers.coming + 40);
    try desk.click(panel.child("close"));
    try desk.draw();
    try desk.wait(drawers.going + 40);
    try expect(statement.drawer.shown == null);
}
