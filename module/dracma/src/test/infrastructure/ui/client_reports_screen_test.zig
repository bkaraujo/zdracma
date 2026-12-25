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
const reports = @import("application/usecases/screen_reports_use_case.zig");
const Id = @import("domain/shared/id.zig").Id;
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
    asked: u32 = 0,

    fn facade(self: *Server) facades.ReportFacade {
        return .{ .context = self, .read_fn = read };
    }

    fn read(context: *anyopaque, scratch: Allocator, _: Id, request: reports.Request) facades.Answer {
        const self: *Server = @ptrCast(@alignCast(context));
        self.asked += 1;

        const remotes = @import("infrastructure/http/client/remote.zig");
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
    try desk.draw();
    try equal(@as(u32, 1), setup.server.asked);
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
