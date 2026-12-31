//! Writes the lines chosen: all or none.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pending = @import("domain/importing/confirm/pending.zig");
const Entry = pending.Entry;
const types = @import("domain/importing/confirm/types.zig");
const Result = types.Result;
const Spec = types.Spec;
const reviews = @import("domain/importing/review.zig");
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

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

    const cycles = @import("domain/importing/review/cycle.zig");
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
