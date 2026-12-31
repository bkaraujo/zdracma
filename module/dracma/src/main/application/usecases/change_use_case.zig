// imports: 18
//! Use case of the changes the screens ask of a ledger: each one is decided by the rules of the domain and written as
//! events only when accepted, through the port `LedgerBook`. What comes back is the refusal the screen shows as it is,
//! or null when it was written: the screen decides nothing. A change the storage did not keep comes back the same way.
const std = @import("std");
const Allocator = std.mem.Allocator;

const LedgerBook = @import("application/ports/ledger_book.zig").LedgerBook;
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
const projects = @import("domain/projects/project.zig");
const events = @import("domain/replication/event.zig");
const ids = @import("domain/shared.zig").id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// Which event a change writes.
const Tag = std.meta.Tag(events.Payload);

/// Writes what the use case decided, as one event of `tag`.
fn written(book: LedgerBook, scratch: Allocator, comptime tag: Tag, outcome: anytype) !?Refusal {
    switch (outcome) {
        .done => |value| return book.write(scratch, &.{@unionInit(events.Payload, @tagName(tag), value)}),
        .refused => |refused| return refused,
    }
}

/// Every change goes through `book`, which has the ledger they are decided on.
pub const ChangeUseCase = struct {
    book: LedgerBook,

    pub fn createAccount(self: ChangeUseCase, scratch: Allocator, spec: chart_edit.CreateSpec) !?Refusal {
        return written(self.book, scratch, .account_created, try chart_edit.create(&self.book.ledger().chart, scratch, spec));
    }

    pub fn changeAccount(self: ChangeUseCase, scratch: Allocator, spec: chart_edit.UpdateSpec) !?Refusal {
        return written(self.book, scratch, .account_changed, try chart_edit.update(&self.book.ledger().chart, scratch, spec));
    }

    pub fn freezeAccount(self: ChangeUseCase, scratch: Allocator, id: ids.Id, inactive: bool) !?Refusal {
        return written(self.book, scratch, .account_frozen, chart_edit.inactivate(&self.book.ledger().chart, id, inactive));
    }

    pub fn deleteAccount(self: ChangeUseCase, scratch: Allocator, spec: removal.Deletion) !?Refusal {
        return written(self.book, scratch, .account_deleted, removal.delete(self.book.ledger(), spec));
    }

    pub fn createTransaction(self: ChangeUseCase, scratch: Allocator, spec: creation.CreateSpec) !?Refusal {
        return written(self.book, scratch, .transaction_written, try creation.create(self.book.ledger(), scratch, spec));
    }

    pub fn changeTransaction(self: ChangeUseCase, scratch: Allocator, spec: updates.UpdateSpec) !?Refusal {
        return written(self.book, scratch, .transaction_written, try updates.update(self.book.ledger(), scratch, spec));
    }

    /// Reversals and refunds of a transaction, as `reversal.zig` decides.
    pub fn reverseTransaction(self: ChangeUseCase, scratch: Allocator, spec: reversals.ReverseSpec) !?Refusal {
        return written(self.book, scratch, .transaction_written, try reversals.reverse(self.book.ledger(), scratch, spec));
    }

    /// The whole budget of a year, in place of the one before.
    pub fn saveBudget(self: ChangeUseCase, scratch: Allocator, budget: budgets.Budget) !?Refusal {
        const ledger = self.book.ledger();
        return written(self.book, scratch, .budget_saved, budgets.save(&ledger.chart, ledger.budgets.get(budget.year).items, budget));
    }

    /// A new project, or the new name of one; `group` is where it goes (none for no group).
    // parameters: 5
    pub fn saveProject(self: ChangeUseCase, scratch: Allocator, id: ids.Id, name: []const u8, group: ?ids.Id) !?Refusal {
        const store = &self.book.ledger().projects;
        const decided = try projects.save(store, scratch, id, name);
        const project = switch (decided) {
            .done => |value| value,
            .refused => |refused| return refused,
        };
        if (group) |wanted| if (!store.groups.contains(wanted)) return projects.missingGroup(wanted);
        var placed = project;
        placed.group = group;
        return self.book.write(scratch, &.{.{ .project_saved = placed }});
    }

    pub fn saveGroup(self: ChangeUseCase, scratch: Allocator, id: ids.Id, name: []const u8) !?Refusal {
        return written(self.book, scratch, .group_saved, try projects.saveGroup(&self.book.ledger().projects, scratch, id, name));
    }

    /// The project archived on `on`, read only; null reopens it.
    pub fn archiveProject(self: ChangeUseCase, scratch: Allocator, id: ids.Id, on: ?date.Date) !?Refusal {
        const store = &self.book.ledger().projects;
        const decided = if (on) |day| projects.archive(store, id, day) else projects.reopen(store, id);
        return written(self.book, scratch, .project_archived, decided);
    }

    /// A new item of a project when `new`, else the item changed.
    pub fn saveItem(self: ChangeUseCase, scratch: Allocator, spec: items.Spec, new: bool) !?Refusal {
        const ledger = self.book.ledger();
        const decided = if (new) try items.create(ledger, scratch, spec) else try items.update(ledger, scratch, spec);
        return written(self.book, scratch, .item_saved, decided);
    }

    /// A transaction with its legs on items of projects, the new items with it.
    pub fn enter(self: ChangeUseCase, scratch: Allocator, spec: entries.Spec) !?Refusal {
        const linked = switch (try entries.entry(self.book.ledger(), scratch, spec)) {
            .done => |value| value,
            .refused => |refused| return refused,
        };
        var list: std.ArrayList(events.Payload) = .empty;
        for (linked.items) |item| try list.append(scratch, .{ .item_saved = item });
        try list.append(scratch, .{ .transaction_written = linked.transaction });
        return self.book.write(scratch, list.items);
    }

    /// The lines chosen of a document, with what they bring: the days of the card, new items and rules learned.
    pub fn importLines(self: ChangeUseCase, scratch: Allocator, spec: confirm.Spec) !?confirm.LineRefusal {
        const changes = switch (try confirm.confirm(self.book.ledger(), scratch, spec)) {
            .done => |value| value,
            .refused => |refused| return refused,
        };
        var list: std.ArrayList(events.Payload) = .empty;
        if (changes.account) |account| try list.append(scratch, .{ .account_changed = account });
        for (changes.items.items) |item| try list.append(scratch, .{ .item_saved = item });
        for (changes.transactions.values()) |transaction| try list.append(scratch, .{ .transaction_written = transaction });
        for (changes.rules.values()) |rule| try list.append(scratch, .{ .rule_saved = rule });
        const refused = try self.book.write(scratch, list.items) orelse return null;
        return .{ .refusal = refused };
    }

    /// A new prefix of the import when `new`, else the prefix changed.
    pub fn saveRule(self: ChangeUseCase, scratch: Allocator, spec: @import("domain/importing/rule.zig").Spec, new: bool) !?Refusal {
        const rules = @import("domain/importing/rule.zig");
        const chart = &self.book.ledger().chart;
        const stored = &self.book.ledger().rules;
        const decided = if (new) try rules.save(stored, chart, scratch, spec) else try rules.update(stored, chart, scratch, spec);
        return written(self.book, scratch, .rule_saved, decided);
    }

    /// Deletes a prefix; what was imported with it stays as it is.
    pub fn deleteRule(self: ChangeUseCase, scratch: Allocator, id: ids.Id) !?Refusal {
        const rules = @import("domain/importing/rule.zig");
        switch (rules.delete(&self.book.ledger().rules, id)) {
            .done => |gone| return self.book.write(scratch, &.{.{ .rule_deleted = .{ .id = gone } }}),
            .refused => |refused| return refused,
        }
    }

    /// Discards a transaction held in the queue of conflicts; what the ledger has of it stays.
    pub fn discard(self: ChangeUseCase, scratch: Allocator, id: ids.Id) !?Refusal {
        return self.book.write(scratch, &.{.{ .conflict_discarded = .{ .id = id } }});
    }

    /// Writes a held transaction again, as it was; refused when it is still held.
    pub fn retry(self: ChangeUseCase, scratch: Allocator, transaction: model.Transaction) !?Refusal {
        if (try self.book.write(scratch, &.{.{ .transaction_written = transaction }})) |refused| return refused;
        return if (self.book.replica().held.find(transaction.id) != null) Refusal.rule("ledger.conflict.held") else null;
    }

    pub fn deleteTransaction(self: ChangeUseCase, scratch: Allocator, id: ids.Id) !?Refusal {
        switch (creation.delete(self.book.ledger(), id)) {
            .done => |gone| return self.book.write(scratch, &.{.{ .transaction_deleted = .{ .id = gone } }}),
            .refused => |refused| return refused,
        }
    }

    /// Closes the ledger up to the end of `period`; null opens it all.
    pub fn close(self: ChangeUseCase, scratch: Allocator, period: ?date.YearMonth) !?Refusal {
        const closing = @import("domain/ledger/closing.zig");
        if (closing.periodRefusal(period)) |refused| return refused;
        return self.book.write(scratch, &.{.{ .ledger_closed = .{ .period = period, .seen = try self.book.replica().versions(scratch) } }});
    }
};
