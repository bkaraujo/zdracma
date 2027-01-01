//! The functions of `screens/form/reported`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const facades = @import("application/screens.zig");
const contexts = @import("infrastructure/ui/screens/context.zig");
const Context = contexts.Context;
const types = @import("infrastructure/ui/screens/form/reported/types.zig");
const Args = types.Args;
const Found = types.Found;
const Key = types.Key;
const Reported = types.Reported;
const themes = @import("infrastructure/ui/toolkit.zig").theme;
const uis = @import("infrastructure/ui/toolkit.zig").ui;
const Ui = uis.Ui;

/// Whether both are the same report of the same ledger, whatever changed in it since.
pub fn same(self: Key, other: Key) bool {
    return std.mem.eql(u8, &self.ledger, &other.ledger) and std.meta.eql(self.request, other.request);
}

pub fn perform(facade: facades.ReportFacade, scratch: Allocator, args: Args) facades.Answer {
    return facade.read(scratch, args.ledger, args.asked);
}

pub fn init(gpa: Allocator) Reported {
    return .{ .arena = .init(gpa), .asking = .init(gpa) };
}

pub fn deinit(self: *Reported) void {
    self.asking.deinit();
    self.arena.deinit();
}

/// The report asked. While a change of the ledger or a new opening of the screen is read again, the one there was
/// stays: a change that was kept never puts the screen back to loading.
pub fn get(self: *Reported, context: *Context, request: facades.Request) !Found {
    const source = context.reports orelse return computed(self, context, request);
    const ledger = context.book.ledger().id;
    const key: Key = .{ .ledger = ledger, .book = context.book.stamp(), .visit = context.visit, .request = request };
    try settle(self, context);
    if (!std.meta.eql(self.asked, @as(?Key, key))) {
        self.asking.drop();
        const again = if (self.asked) |last| last.visit == key.visit and last.same(key) else false;
        // The version only goes up with a change kept: a ledger read again (F5) is another reading of the same one.
        const changed = if (self.asked) |last| again and last.book.version != key.book.version else false;
        if (changed and source.facade.kept_here) {
            const found = try facades.answer(context.book.ledger(), context.scratch, request);
            self.asked = key;
            try keep(self, found);
            return .{ .ready = &self.value };
        }
        try self.asking.ask(source.runner, source.facade, .{ .ledger = ledger, .asked = .{ .request = request, .again = again } });
        self.asked = key;
        try settle(self, context);
    }
    if (self.held) |held| {
        if (held.same(key)) return .{ .ready = &self.value };
    }
    return if (self.asking.waiting) .loading else .failed;
}

fn computed(self: *Reported, context: *Context, request: facades.Request) !Found {
    const key: Key = .{ .ledger = context.book.ledger().id, .book = context.book.stamp(), .visit = 0, .request = request };
    if (self.held) |held| {
        if (std.meta.eql(held, key)) return .{ .ready = &self.value };
    }
    self.held = null;
    _ = self.arena.reset(.retain_capacity);
    self.value = try facades.answer(context.book.ledger(), self.arena.allocator(), request);
    self.held = key;
    return .{ .ready = &self.value };
}

/// Takes the answer that came, if one did.
fn settle(self: *Reported, context: *Context) !void {
    const answer = self.asking.take() orelse return;
    switch (answer.result) {
        .report => |found| try keep(self, found),
        .refused => |refusal| context.warn(try context.refusal(refusal)),
        // The window goes back to Entrar.
        .expired => context.book.expired = true,
    }
}

/// `found`, what was last asked, takes the place of the report there was; copied, so that it outlives the ledger.
fn keep(self: *Reported, found: facades.Report) !void {
    self.held = null;
    _ = self.arena.reset(.retain_capacity);
    const copies = @import("infrastructure/ui/shell.zig").copy;
    self.value = try copies.deep(self.arena.allocator(), found);
    self.held = self.asked;
}

/// What stands where a report will be, while there is none.
pub fn placeholder(ui: *Ui, theme: *const themes.Theme, found: Found) !void {
    const cards = @import("infrastructure/ui/widgets.zig").card;
    const texts = @import("infrastructure/ui/widgets.zig").text;
    const messages = @import("domain/shared.zig").messages;
    const line = if (found == .failed) messages.text("shell.report.failed") else messages.text("widgets.loading");
    try cards.begin(ui, theme, .{ .name = "waiting" }, .{ .height = .{ .grow = 1 } });
    try texts.label(ui, theme, .{ .name = "text" }, line, .{ .kind = .muted, .width = .{ .grow = 1 } });
    try cards.end(ui);
}
