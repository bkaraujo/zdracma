//! A report a screen draws, kept between frames: each event (a move of the pointer) draws a frame, and the report reads
//! the whole ledger. In the client mode it is asked of the server, which computes it, on the queue of the reads, and the
//! screen draws what came or that it is on its way; in the others it is computed here from the ledger. It is asked or
//! computed again only when what it depends on changes: the ledger read (never told by its address, which another ledger
//! takes), its version, what is asked and, in the client mode, the screen being opened again.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/ports/report_facade.zig");
const reports = @import("application/usecases/screen_reports_use_case.zig");
const Id = @import("domain/shared/id.zig").Id;
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const books = @import("infrastructure/ui/shell/book.zig");
const runners = @import("infrastructure/ui/shell/runner.zig");
const themes = @import("infrastructure/ui/toolkit/theme.zig");
const uis = @import("infrastructure/ui/toolkit/ui.zig");
const Ui = uis.Ui;

/// Where the reports of the client mode come from, and the queue they are asked on (none: asked at once).
pub const Source = struct { facade: facades.ReportFacade, runner: ?*runners.Runner = null };

/// What a report depends on; `visit` is which opening of the screen it was asked at.
const Key = struct {
    ledger: Id,
    book: books.Stamp,
    visit: u32,
    request: reports.Request,

    /// Whether both are the same report of the same ledger, whatever changed in it since.
    fn same(self: Key, other: Key) bool {
        return std.mem.eql(u8, &self.ledger, &other.ledger) and std.meta.eql(self.request, other.request);
    }
};

/// A question to the server: of which ledger, and the report asked.
const Args = struct { ledger: Id, asked: facades.Asked };

fn perform(facade: facades.ReportFacade, scratch: Allocator, args: Args) facades.Answer {
    return facade.read(scratch, args.ledger, args.asked);
}

/// The report asked of the facade through the runner, answered by `perform`.
const Asking = runners.Ask(facades.ReportFacade, Args, facades.Answer, perform);

/// What there is to draw: the report, that it is on its way, or that it could not be read (the notice said why).
pub const Found = union(enum) { ready: *const reports.Report, loading, failed };

/// One report of a screen, kept until what it depends on (`Key`) changes. What `get` gives points into it.
pub const Reported = struct {
    /// Where `value` lives; emptied when another report takes its place.
    arena: std.heap.ArenaAllocator,
    /// What `value` is of; none while there is none.
    held: ?Key = null,
    value: reports.Report = undefined,
    /// What was last asked of the server.
    asked: ?Key = null,
    asking: Asking,

    pub fn init(gpa: Allocator) Reported {
        return .{ .arena = .init(gpa), .asking = .init(gpa) };
    }

    pub fn deinit(self: *Reported) void {
        self.asking.deinit();
        self.arena.deinit();
    }

    /// The report asked. While a change of the ledger or a new opening of the screen is read again, the one there was
    /// stays: a change that was kept never puts the screen back to loading.
    pub fn get(self: *Reported, context: *Context, request: reports.Request) !Found {
        const source = context.reports orelse return self.computed(context, request);
        const ledger = context.book.ledger().id;
        const key: Key = .{ .ledger = ledger, .book = context.book.stamp(), .visit = context.visit, .request = request };
        try self.settle(context);
        if (!std.meta.eql(self.asked, @as(?Key, key))) {
            self.asking.drop();
            const again = if (self.asked) |last| last.visit == key.visit and last.same(key) else false;
            try self.asking.ask(source.runner, source.facade, .{ .ledger = ledger, .asked = .{ .request = request, .again = again } });
            self.asked = key;
            try self.settle(context);
        }
        if (self.held) |held| {
            if (held.same(key)) return .{ .ready = &self.value };
        }
        return if (self.asking.waiting) .loading else .failed;
    }

    fn computed(self: *Reported, context: *Context, request: reports.Request) !Found {
        const key: Key = .{ .ledger = context.book.ledger().id, .book = context.book.stamp(), .visit = 0, .request = request };
        if (self.held) |held| {
            if (std.meta.eql(held, key)) return .{ .ready = &self.value };
        }
        self.held = null;
        _ = self.arena.reset(.retain_capacity);
        self.value = try reports.answer(context.book.ledger(), self.arena.allocator(), request);
        self.held = key;
        return .{ .ready = &self.value };
    }

    /// Takes the answer that came, if one did.
    fn settle(self: *Reported, context: *Context) !void {
        const answer = self.asking.take() orelse return;
        switch (answer.result) {
            .report => |found| {
                self.held = null;
                _ = self.arena.reset(.retain_capacity);
                const copies = @import("infrastructure/ui/shell/copy.zig");
                self.value = try copies.deep(self.arena.allocator(), found);
                self.held = self.asked;
            },
            .refused => |refusal| context.warn(try context.refusal(refusal)),
            // The window goes back to Entrar.
            .expired => context.book.expired = true,
        }
    }
};

/// What stands where a report will be, while there is none.
pub fn placeholder(ui: *Ui, theme: *const themes.Theme, found: Found) !void {
    const cards = @import("infrastructure/ui/widgets/card.zig");
    const texts = @import("infrastructure/ui/widgets/text.zig");
    const messages = @import("domain/shared/messages.zig");
    const line = if (found == .failed) messages.text("shell.report.failed") else messages.text("widgets.loading");
    try cards.begin(ui, theme, .{ .name = "waiting" }, .{ .height = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "text" }, line, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try cards.end(ui);
}
