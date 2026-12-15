// imports: 12
//! The changes the screens ask of the ledger: each one is decided by a use case of the domain and written as events
//! only when accepted. What comes back is the refusal to show, or null when it was written.
const std = @import("std");
const ids = @import("domain/id.zig");
const date = @import("domain/date.zig");
const refusals = @import("domain/refusal.zig");
const events = @import("domain/event/event.zig");
const chart_edit = @import("domain/accounting/chart_edit.zig");
const removal = @import("domain/accounting/removal.zig");
const creation = @import("domain/accounting/create.zig");
const updates = @import("domain/accounting/update.zig");
const reversals = @import("domain/accounting/reversal.zig");
const budgets = @import("domain/budget/budget.zig");
const books = @import("app/book.zig");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Refusal = refusals.Refusal;
const Book = books.Book;
const Tag = std.meta.Tag(events.Payload);

/// Writes what the use case decided, as one event of `tag`.
fn written(book: *Book, scratch: Allocator, comptime tag: Tag, outcome: anytype) !?Refusal {
    switch (outcome) {
        .done => |value| try book.write(scratch, &.{@unionInit(events.Payload, @tagName(tag), value)}),
        .refused => |refused| return refused,
    }
    return null;
}

pub fn createAccount(book: *Book, scratch: Allocator, spec: chart_edit.CreateSpec) !?Refusal {
    return written(book, scratch, .account_created, try chart_edit.create(&book.ledger().chart, scratch, spec));
}

pub fn changeAccount(book: *Book, scratch: Allocator, spec: chart_edit.UpdateSpec) !?Refusal {
    return written(book, scratch, .account_changed, try chart_edit.update(&book.ledger().chart, scratch, spec));
}

pub fn freezeAccount(book: *Book, scratch: Allocator, id: ids.Id, inactive: bool) !?Refusal {
    return written(book, scratch, .account_frozen, chart_edit.inactivate(&book.ledger().chart, id, inactive));
}

pub fn deleteAccount(book: *Book, scratch: Allocator, spec: removal.Deletion) !?Refusal {
    return written(book, scratch, .account_deleted, removal.delete(book.ledger(), spec));
}

pub fn createTransaction(book: *Book, scratch: Allocator, spec: creation.CreateSpec) !?Refusal {
    return written(book, scratch, .transaction_written, try creation.create(book.ledger(), scratch, spec));
}

pub fn changeTransaction(book: *Book, scratch: Allocator, spec: updates.UpdateSpec) !?Refusal {
    return written(book, scratch, .transaction_written, try updates.update(book.ledger(), scratch, spec));
}

/// Reversals and refunds of a transaction, as `reversal.zig` decides.
pub fn reverseTransaction(book: *Book, scratch: Allocator, spec: reversals.ReverseSpec) !?Refusal {
    return written(book, scratch, .transaction_written, try reversals.reverse(book.ledger(), scratch, spec));
}

/// The whole budget of a year, in place of the one before.
pub fn saveBudget(book: *Book, scratch: Allocator, budget: budgets.Budget) !?Refusal {
    return written(book, scratch, .budget_saved, budgets.save(&book.ledger().chart, budget));
}

pub fn deleteTransaction(book: *Book, scratch: Allocator, id: ids.Id) !?Refusal {
    switch (creation.delete(book.ledger(), id)) {
        .done => |gone| try book.write(scratch, &.{.{ .transaction_deleted = .{ .id = gone } }}),
        .refused => |refused| return refused,
    }
    return null;
}

/// Closes the ledger up to the end of `period`; null opens it all.
pub fn close(book: *Book, scratch: Allocator, period: ?date.YearMonth) !void {
    try book.write(scratch, &.{.{ .ledger_closed = .{ .period = period, .seen = try book.replica.versions(scratch) } }});
}

/// The day of the clock of `io`, in UTC.
pub fn today(io: Io) date.Date {
    const ms = Io.Clock.real.now(io).toMilliseconds();
    return date.fromSerial(@intCast(@divFloor(ms, std.time.ms_per_day)));
}
