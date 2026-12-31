// imports: 17
//! The changes the screens ask of the book: each one goes to `ChangeUseCase`, which decides it by the rules of the
//! domain and writes it; what comes back is the refusal to show as it is, or null when it was written.
const std = @import("std");
const Allocator = std.mem.Allocator;

const ChangeUseCase = @import("application/usecases/change_use_case.zig").ChangeUseCase;
const date = @import("commons/time.zig").date;
const budgets = @import("domain/budget/budget.zig");
const confirm = @import("domain/importing/confirm.zig");
const chart_edit = @import("domain/ledger.zig").chart.edit;
const creation = @import("domain/ledger.zig").transaction.creation;
const model = @import("domain/ledger.zig").transaction;
const removal = @import("domain/ledger.zig").chart.removal;
const reversals = @import("domain/ledger.zig").transaction.reversal;
const updates = @import("domain/ledger.zig").transaction.update;
const entries = @import("domain/projects/entry.zig");
const items = @import("domain/projects/item.zig");
const Refusal = @import("domain/shared.zig").refusal.Refusal;
const ids = @import("domain/shared.zig").id;
const books = @import("infrastructure/ui/shell/book.zig");
const Book = books.Book;

fn changes(book: *Book) ChangeUseCase {
    return .{ .book = book.port() };
}

pub fn createAccount(book: *Book, scratch: Allocator, spec: chart_edit.CreateSpec) !?Refusal {
    return changes(book).createAccount(scratch, spec);
}

pub fn changeAccount(book: *Book, scratch: Allocator, spec: chart_edit.UpdateSpec) !?Refusal {
    return changes(book).changeAccount(scratch, spec);
}

pub fn freezeAccount(book: *Book, scratch: Allocator, id: ids.Id, inactive: bool) !?Refusal {
    return changes(book).freezeAccount(scratch, id, inactive);
}

pub fn deleteAccount(book: *Book, scratch: Allocator, spec: removal.Deletion) !?Refusal {
    return changes(book).deleteAccount(scratch, spec);
}

pub fn createTransaction(book: *Book, scratch: Allocator, spec: creation.CreateSpec) !?Refusal {
    return changes(book).createTransaction(scratch, spec);
}

pub fn changeTransaction(book: *Book, scratch: Allocator, spec: updates.UpdateSpec) !?Refusal {
    return changes(book).changeTransaction(scratch, spec);
}

/// Reversals and refunds of a transaction, as `reversal.zig` decides.
pub fn reverseTransaction(book: *Book, scratch: Allocator, spec: reversals.ReverseSpec) !?Refusal {
    return changes(book).reverseTransaction(scratch, spec);
}

/// The whole budget of a year, in place of the one before.
pub fn saveBudget(book: *Book, scratch: Allocator, budget: budgets.Budget) !?Refusal {
    return changes(book).saveBudget(scratch, budget);
}

/// A new project, or the new name of one; `group` is where it goes (none for no group).
// parameters: 5
pub fn saveProject(book: *Book, scratch: Allocator, id: ids.Id, name: []const u8, group: ?ids.Id) !?Refusal {
    return changes(book).saveProject(scratch, id, name, group);
}

pub fn saveGroup(book: *Book, scratch: Allocator, id: ids.Id, name: []const u8) !?Refusal {
    return changes(book).saveGroup(scratch, id, name);
}

/// The project archived on `on`, read only; null reopens it.
pub fn archiveProject(book: *Book, scratch: Allocator, id: ids.Id, on: ?date.Date) !?Refusal {
    return changes(book).archiveProject(scratch, id, on);
}

/// A new item of a project when `new`, else the item changed.
pub fn saveItem(book: *Book, scratch: Allocator, spec: items.Spec, new: bool) !?Refusal {
    return changes(book).saveItem(scratch, spec, new);
}

/// A transaction with its legs on items of projects, the new items with it.
pub fn enter(book: *Book, scratch: Allocator, spec: entries.Spec) !?Refusal {
    return changes(book).enter(scratch, spec);
}

/// The lines chosen of a document, with what they bring: the days of the card, new items and rules learned.
pub fn importLines(book: *Book, scratch: Allocator, spec: confirm.Spec) !?confirm.LineRefusal {
    return changes(book).importLines(scratch, spec);
}

/// A new prefix of the import when `new`, else the prefix changed.
pub fn saveRule(book: *Book, scratch: Allocator, spec: @import("domain/importing/rule.zig").Spec, new: bool) !?Refusal {
    return changes(book).saveRule(scratch, spec, new);
}

/// Deletes a prefix; what was imported with it stays as it is.
pub fn deleteRule(book: *Book, scratch: Allocator, id: ids.Id) !?Refusal {
    return changes(book).deleteRule(scratch, id);
}

/// Discards a transaction held in the queue of conflicts; what the ledger has of it stays.
pub fn discard(book: *Book, scratch: Allocator, id: ids.Id) !?Refusal {
    return changes(book).discard(scratch, id);
}

/// Writes a held transaction again, as it was; refused when it is still held.
pub fn retry(book: *Book, scratch: Allocator, transaction: model.Transaction) !?Refusal {
    return changes(book).retry(scratch, transaction);
}

pub fn deleteTransaction(book: *Book, scratch: Allocator, id: ids.Id) !?Refusal {
    return changes(book).deleteTransaction(scratch, id);
}

/// Closes the ledger up to the end of `period`; null opens it all.
pub fn close(book: *Book, scratch: Allocator, period: ?date.YearMonth) !?Refusal {
    return changes(book).close(scratch, period);
}
