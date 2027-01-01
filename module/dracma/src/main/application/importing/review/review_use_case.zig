//! The functions of `importing/review`; the types name the ones that are their methods.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("application/importing/review/types.zig");
const Account = types.Account;
const Choice = types.Choice;
const Held = types.Held;
const Line = types.Line;
const Review = types.Review;
const ReviewUseCase = types.ReviewUseCase;
const Source = types.Source;
const confirm = @import("domain/importing.zig").confirm;
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const Transaction = @import("domain/ledger.zig").transaction.Transaction;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;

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
        .document = document, .accounts = try fitting(self, scratch, document), .account = into, .total = document.total(),
        .matches = document.declared.eql(document.total()), .lines = &.{}, .count = 0, .chosen_total = .zero, .missing = 0,
        .duplicates = 0, .warning = "",
    };
    const lines = try scratch.alloc(Line, found.lines.len);
    for (lines, found.lines, 0..) |*slot, line, index| {
        slot.* = try lineOf(self, scratch, line, @intCast(index), choices);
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

    const records = @import("application/records.zig");
    if (shown) |id| {
        const colors: records.RecordsUseCase = .{ .ledger = self.ledger };
        category_name = try categoryName(self, scratch, id);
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
    const entries = @import("application/entries.zig");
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
