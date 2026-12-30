//! Writing the lines chosen of a document: all or none.
const std = @import("std");
const Allocator = std.mem.Allocator;

const written = @import("domain/importing/changes.zig");
const documents = @import("domain/importing/document.zig");
const pending = @import("domain/importing/pending.zig");
const Entry = pending.Entry;
const reviews = @import("domain/importing/review.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const Ledger = ledgers.Ledger;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// The document, the account it goes into and the lines chosen to be written.
pub const Spec = struct {
    document: documents.Document,
    account: Id,
    entries: []const Entry,
    /// Writes even when the lines don't add up to the total declared.
    accept_difference: bool = false,
    source: ids.Source,
};

/// The line refused; null is the whole.
pub const LineRefusal = struct { index: ?i64 = null, refusal: Refusal };

/// All that is to be written, or the first refusal found, which leaves the ledger as it is.
pub const Result = union(enum) { done: written.Changes, refused: LineRefusal };

/// Only decides; `changes.apply` writes.
pub fn confirm(ledger: *const Ledger, a: Allocator, spec: Spec) Allocator.Error!Result {
    if (spec.entries.len == 0) return whole(.rule("import.lines.none"));
    if (differs(spec)) return whole(.rule("import.total.mismatch"));
    const review = switch (try reviews.review(ledger, a, spec.document, spec.account)) {
        .refused => |refused| return whole(refused),
        .done => |done| done,
    };
    var draft: pending.Pending = .{ .ledger = ledger, .a = a, .account = spec.account, .source = spec.source };
    for (spec.entries) |entry| {
        const line = lineOf(review, entry.index) orelse return at(entry, .notFound("import.line.gone"));
        if (try draft.write(line, entry)) |refused| return at(entry, refused);
    }

    const cycles = @import("domain/importing/cycle.zig");
    draft.changes.account = cycles.filled(ledger.chart.get(spec.account), review.cycle);
    return .{ .done = draft.changes };
}

fn differs(spec: Spec) bool {
    return !spec.accept_difference and !spec.document.declared.eql(spec.document.total());
}

fn lineOf(review: reviews.Review, index: i64) ?reviews.Line {
    if (index < 0 or index >= review.lines.len) return null;
    return review.lines[@intCast(index)];
}

fn whole(refusal: Refusal) Result {
    return .{ .refused = .{ .refusal = refusal } };
}

fn at(entry: Entry, refusal: Refusal) Result {
    return .{ .refused = .{ .index = entry.index, .refusal = refusal } };
}
