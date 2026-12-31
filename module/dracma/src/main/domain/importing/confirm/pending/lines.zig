//! Takes one line after the other.
const std = @import("std");
const Allocator = std.mem.Allocator;

const types = @import("domain/importing/confirm/pending/types.zig");
const Entry = types.Entry;
const Pending = types.Pending;
const reviews = @import("domain/importing/review.zig");
const targets = @import("domain/importing/review/targets.zig");
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

fn offers(list: []const targets.Target, wanted: targets.Target) bool {
    for (list) |target| {
        if (target.same(wanted)) return true;
    }
    return false;
}

pub fn write(self: *Pending, line: reviews.Line, entry: Entry) Allocator.Error!?Refusal {
    if (line.status != .new) return .rule("import.line.not_new");

    const new_line = @import("domain/importing/confirm/new_line.zig");
    const target = entry.target orelse return new_line.write(self, line, entry);
    return self.givenBack(line, target);
}

// unwraps: 1
pub fn givenBack(self: *Pending, line: reviews.Line, target: targets.Target) Allocator.Error!?Refusal {
    const gone: Refusal = .rule("import.reversal.gone");
    if (!offers(line.targets, target)) return gone;
    // A target offered is of a purchase of the ledger.
    const current = self.changes.transactions.get(target.purchase) orelse self.ledger.transactions.find(target.purchase).?.*;

    const given_back = @import("domain/importing/confirm/given_back.zig");
    const credit: given_back.Credit = .{ .target = target, .line = line.parsed };
    switch (try given_back.givenBack(self.ledger, self.a, current, credit, self.source)) {
        .refused => |refused| return refused,
        .done => |result| try self.changes.transactions.put(self.a, result.id, result),
    }
    return null;
}
