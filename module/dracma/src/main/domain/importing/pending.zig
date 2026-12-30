//! A confirmation under way, so that a later line sees what an earlier one did.
const std = @import("std");
const Allocator = std.mem.Allocator;

const changes = @import("domain/importing/changes.zig");
const new_line = @import("domain/importing/new_line.zig");
const reviews = @import("domain/importing/review.zig");
const targets = @import("domain/importing/targets.zig");
const ledgers = @import("domain/ledger/ledger.zig");
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// A line to write: into a category, or giving back a target.
pub const Entry = struct {
    index: i64,
    category: ?Id = null,
    /// Blank repeats the name of the bank.
    description: []const u8 = "",
    target: ?targets.Target = null,
    /// The item of a project of the leg of the category.
    link: ?new_line.Link = null,
};

/// The confirmation of one document: what each line adds goes to `changes`, and the ledger is only read.
pub const Pending = struct {
    ledger: *const ledgers.Ledger,
    a: Allocator,
    account: Id,
    source: ids.Source,
    changes: changes.Changes = .{},

    pub fn write(self: *Pending, line: reviews.Line, entry: Entry) Allocator.Error!?Refusal {
        if (line.status != .new) return .rule("import.line.not_new");
        const target = entry.target orelse return new_line.write(self, line, entry);
        return self.givenBack(line, target);
    }

    // unwraps: 1
    fn givenBack(self: *Pending, line: reviews.Line, target: targets.Target) Allocator.Error!?Refusal {
        const gone: Refusal = .rule("import.reversal.gone");
        if (!offers(line.targets, target)) return gone;
        // A target offered is of a purchase of the ledger.
        const current = self.changes.transactions.get(target.purchase) orelse self.ledger.transactions.find(target.purchase).?.*;

        const given_back = @import("domain/importing/given_back.zig");
        const credit: given_back.Credit = .{ .target = target, .line = line.parsed };
        switch (try given_back.givenBack(self.ledger, self.a, current, credit, self.source)) {
            .refused => |refused| return refused,
            .done => |result| try self.changes.transactions.put(self.a, result.id, result),
        }
        return null;
    }
};

fn offers(list: []const targets.Target, wanted: targets.Target) bool {
    for (list) |target| {
        if (target.same(wanted)) return true;
    }
    return false;
}
