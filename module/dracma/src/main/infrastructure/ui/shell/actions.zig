// imports: 17
//! The changes the screens ask of the ledger: each one is decided by a use case of the domain and written as events
//! only when accepted. What comes back is the refusal to show, or null when it was written.
const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;

const books = @import("infrastructure/ui/shell/book.zig");
const Book = books.Book;
const chart_edit = @import("domain/ledger/chart_edit.zig");
const creation = @import("domain/ledger/create.zig");
const removal = @import("domain/ledger/removal.zig");
const reversals = @import("domain/ledger/reversal.zig");
const model = @import("domain/ledger/transaction.zig");
const updates = @import("domain/ledger/update.zig");
const budgets = @import("domain/budget/budget.zig");
const date = @import("domain/shared/date.zig");
const events = @import("domain/replication/event.zig");
const ids = @import("domain/shared/id.zig");
const confirm = @import("domain/importing/confirm.zig");
const entries = @import("domain/projects/entry.zig");
const items = @import("domain/projects/item.zig");
const projects = @import("domain/projects/project.zig");
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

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

/// A new project, or the new name of one; `group` is where it goes (none for no group).
// parameters: 5
pub fn saveProject(book: *Book, scratch: Allocator, id: ids.Id, name: []const u8, group: ?ids.Id) !?Refusal {
    const decided = try projects.save(&book.ledger().projects, scratch, id, name);
    const project = switch (decided) {
        .done => |value| value,
        .refused => |refused| return refused,
    };
    var placed = project;
    placed.group = group;
    try book.write(scratch, &.{.{ .project_saved = placed }});
    return null;
}

pub fn saveGroup(book: *Book, scratch: Allocator, id: ids.Id, name: []const u8) !?Refusal {
    return written(book, scratch, .group_saved, try projects.saveGroup(&book.ledger().projects, scratch, id, name));
}

/// The project archived on `on`, read only; null reopens it.
pub fn archiveProject(book: *Book, scratch: Allocator, id: ids.Id, on: ?date.Date) !?Refusal {
    const store = &book.ledger().projects;
    const decided = if (on) |day| projects.archive(store, id, day) else projects.reopen(store, id);
    return written(book, scratch, .project_archived, decided);
}

/// A new item of a project when `new`, else the item changed.
pub fn saveItem(book: *Book, scratch: Allocator, spec: items.Spec, new: bool) !?Refusal {
    const ledger = book.ledger();
    const decided = if (new) try items.create(ledger, scratch, spec) else try items.update(ledger, scratch, spec);
    return written(book, scratch, .item_saved, decided);
}

/// A transaction with its legs on items of projects, the new items with it.
pub fn enter(book: *Book, scratch: Allocator, spec: entries.Spec) !?Refusal {
    const linked = switch (try entries.entry(book.ledger(), scratch, spec)) {
        .done => |value| value,
        .refused => |refused| return refused,
    };
    var list: std.ArrayList(events.Payload) = .empty;
    for (linked.items) |item| try list.append(scratch, .{ .item_saved = item });
    try list.append(scratch, .{ .transaction_written = linked.transaction });
    try book.write(scratch, list.items);
    return null;
}

/// The lines chosen of a document, with what they bring: the days of the card, new items and rules learned.
pub fn importLines(book: *Book, scratch: Allocator, spec: confirm.Spec) !?confirm.LineRefusal {
    const changes = switch (try confirm.confirm(book.ledger(), scratch, spec)) {
        .done => |value| value,
        .refused => |refused| return refused,
    };
    var list: std.ArrayList(events.Payload) = .empty;
    if (changes.account) |account| try list.append(scratch, .{ .account_changed = account });
    for (changes.items.items) |item| try list.append(scratch, .{ .item_saved = item });
    for (changes.transactions.values()) |transaction| try list.append(scratch, .{ .transaction_written = transaction });
    for (changes.rules.values()) |rule| try list.append(scratch, .{ .rule_saved = rule });
    try book.write(scratch, list.items);
    return null;
}

/// Discards a transaction held in the queue of conflicts.
pub fn discard(book: *Book, scratch: Allocator, id: ids.Id) !void {
    try book.write(scratch, &.{.{ .transaction_deleted = .{ .id = id } }});
}

/// Writes a held transaction again, as it was; true when it is still held.
pub fn retry(book: *Book, scratch: Allocator, transaction: model.Transaction) !bool {
    try book.write(scratch, &.{.{ .transaction_written = transaction }});
    return book.replica.held.find(transaction.id) != null;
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
