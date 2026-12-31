//! Importação as the server computes it, so that a client only draws it: a document read from a file of a bank, seen
//! against the account it goes into (the one asked, or the most likely), each line with whether it is new, where it
//! goes and why, and what the client chose for it (imported or not, into which category); and what the choices come to
//! (how many lines go, their total, the warning that stops Importar). Writing them is `confirmed`: the lines chosen,
//! all or none, through the use case of changes. The results live in `scratch` and borrow from the ledger and the
//! document: valid until either changes.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const confirm = @import("domain/importing.zig").confirm;
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const Transaction = @import("domain/ledger.zig").transaction.Transaction;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;

/// What the client chose for a line: imported or not, into which category (none keeps the one suggested) and with what
/// description (blank keeps the one suggested).
pub const Choice = struct { index: u32, include: bool, category: ?Id = null, description: []const u8 = "" };

/// Why a line goes where it goes: a rule, the history of its name, the client's choice, or nothing yet.
pub const Source = enum { none, rule, history, chosen };

/// A line of the document as the screen shows it, the client's choice already in it.
pub const Line = struct {
    index: u32,
    day: date.Date,
    /// As the bank wrote it.
    name: []const u8,
    /// What it is written with: the one typed, that of the prefix, or the most used for the name; blank repeats the name.
    description: []const u8,
    amount: Money,
    status: reviews.Status,
    /// Only a new line is imported.
    include: bool,
    category: ?Id,
    /// "Moradia · Aluguel": the category under its groups, without the root.
    category_name: []const u8,
    color: u32,
    source: Source,
    /// The note it is written with, of the prefix; blank without one.
    note: []const u8,
    /// The prefix its name starts with; blank without one.
    prefix: []const u8,
};

/// An account the document may go into.
pub const Account = struct { id: Id, name: []const u8 };

/// The document against an account, and what the choices come to.
pub const Review = struct {
    document: Document,
    /// Those the document may go into, in the order of the chart.
    accounts: []const Account,
    account: Id,
    /// What the lines add up to, against what the document declares.
    total: Money,
    matches: bool,
    lines: []const Line,
    /// Of the lines chosen: how many, their total, how many are without a category.
    count: u32,
    chosen_total: Money,
    missing: u32,
    /// Those in the ledger already, without the ones of a month closed.
    duplicates: u32,
    /// Why Importar can't go yet; empty when it can.
    warning: []const u8,
};

/// A transaction held in the queue of conflicts: why, an account of it deleted or its month closed.
pub const Held = struct { id: Id, day: date.Date, description: []const u8, account_deleted: bool, amount: Money };

/// Reads `ledger` and changes nothing: importing is up to `ChangeUseCase`, with what `specOf` makes.
pub const ReviewUseCase = struct {
    ledger: *const Ledger,

    /// The document against `account` (the most likely without one), with the choices made.
    // parameters: 5
    pub fn review(self: ReviewUseCase, scratch: Allocator, document: Document, account: ?Id, choices: []const Choice) !refusals.Outcome(Review) {
        const into = account orelse switch (try reviews.likely(self.ledger, scratch, document)) {
            .done => |id| id,
            .refused => |refused| return .{ .refused = refused },
        };
        const found = switch (try reviews.review(self.ledger, scratch, document, into)) {
            .done => |value| value,
            .refused => |refused| return .{ .refused = refused },
        };
        var result: Review = .{
            .document = document, .accounts = try self.fitting(scratch, document), .account = into, .total = document.total(),
            .matches = document.declared.eql(document.total()), .lines = &.{}, .count = 0, .chosen_total = .zero, .missing = 0,
            .duplicates = 0, .warning = "",
        };
        const lines = try scratch.alloc(Line, found.lines.len);
        for (lines, found.lines, 0..) |*slot, line, index| {
            slot.* = try self.lineOf(scratch, line, @intCast(index), choices);
            result.duplicates += @intFromBool(line.status == .duplicate);
            if (!slot.include) continue;
            result.count += 1;
            result.chosen_total = result.chosen_total.plus(slot.amount);
            result.missing += @intFromBool(slot.category == null);
        }
        result.lines = lines;
        result.warning = try warningOf(scratch, result.count, result.missing);
        return .{ .done = result };
    }

    fn lineOf(self: ReviewUseCase, scratch: Allocator, line: reviews.Line, index: u32, choices: []const Choice) Allocator.Error!Line {
        const choice = choiceOf(choices, index);
        const fresh = line.status == .new;
        var category = line.category;
        var source: Source = switch (line.source) {
            .rule => .rule,
            .history => .history,
            .none => .none,
        };
        if (choice) |made| if (made.category) |picked| {
            category = picked;
            source = .chosen;
        };
        const shown: ?Id = if (category) |id| (if (self.ledger.chart.find(id) != null) id else null) else null;
        var category_name: []const u8 = "";
        var color: u32 = 0;

        const records = @import("application/usecases/records_use_case.zig");
        if (shown) |id| {
            const colors: records.RecordsUseCase = .{ .ledger = self.ledger };
            category_name = try self.categoryName(scratch, id);
            color = try colors.colorOf(scratch, id);
        }
        const wanted = if (choice) |made| made.include else true;
        const typed = if (choice) |made| made.description else "";
        return .{
            .index = index,
            .day = line.parsed.date,
            .name = line.parsed.name,
            .description = if (typed.len > 0) typed else line.described() orelse "",
            .amount = line.parsed.amount,
            .status = line.status,
            .include = fresh and wanted,
            .category = shown,
            .category_name = category_name,
            .color = color,
            .source = if (shown == null) .none else source,
            .note = line.note() orelse "",
            .prefix = line.prefix(),
        };
    }

    /// Conflitos: the transactions held, as the queue keeps them.
    pub fn held(self: ReviewUseCase, scratch: Allocator, all: []const Transaction) Allocator.Error![]const Held {
        const result = try scratch.alloc(Held, all.len);
        for (result, all) |*slot, transaction| {
            var deleted = false;
            for (transaction.legs) |leg| deleted = deleted or self.ledger.chart.find(leg.account) == null;
            const description = transaction.shown();
            slot.* = .{
                .id = transaction.id,
                .day = transaction.date,
                .description = description,
                .account_deleted = deleted,
                .amount = transaction.amount(),
            };
        }
        return result;
    }

    fn categoryName(self: ReviewUseCase, scratch: Allocator, id: Id) Allocator.Error![]const u8 {
        const entries = @import("application/usecases/entries_use_case.zig");
        const names: entries.EntriesUseCase = .{ .ledger = self.ledger };
        return names.path(scratch, id);
    }

    fn fitting(self: ReviewUseCase, scratch: Allocator, document: Document) Allocator.Error![]const Account {
        const cycles = @import("domain/importing.zig").review.cycle;
        var result: std.ArrayList(Account) = .empty;
        for (try reviews.accounts(self.ledger, scratch)) |id| {
            const account = self.ledger.chart.get(id);
            if (cycles.fits(account, document)) try result.append(scratch, .{ .id = id, .name = account.name });
        }
        return result.items;
    }
};

fn choiceOf(choices: []const Choice, index: u32) ?Choice {
    for (choices) |choice| {
        if (choice.index == index) return choice;
    }
    return null;
}

/// Why Importar can't go yet: nothing chosen, or a line chosen without a category; empty when it can.
pub fn warningOf(scratch: Allocator, chosen: u32, missing: u32) Allocator.Error![]const u8 {
    const messages = @import("domain/shared.zig").messages;
    if (chosen == 0) return messages.text("import.warning.none");
    if (missing == 0) return "";
    const i18n = @import("commons/i18n.zig");
    const count = [_]i18n.Arg{.{ .name = "count", .value = .{ .plain = missing } }};
    if (missing == 1) return messages.fill(scratch, "import.warning.uncategorized.one", &count);
    return messages.fill(scratch, "import.warning.uncategorized.many", &count);
}

/// The spec of writing what was chosen of `found`: the lines chosen, each into its category, all or none.
pub fn specOf(scratch: Allocator, found: Review, accept_difference: bool, source: ids.Source) Allocator.Error!confirm.Spec {
    const pending = @import("domain/importing.zig").confirm.pending;
    var chosen: std.ArrayList(pending.Entry) = .empty;
    for (found.lines) |line| {
        if (line.include) try chosen.append(scratch, .{ .index = line.index, .category = line.category, .description = line.description });
    }
    const entries_chosen = chosen.items;
    return .{
        .document = found.document,
        .account = found.account,
        .entries = entries_chosen,
        .accept_difference = accept_difference,
        .source = source,
    };
}
