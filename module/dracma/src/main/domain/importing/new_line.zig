//! A line written as a transaction of two legs, between the account and the category.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pending = @import("domain/importing/pending.zig");
const Pending = pending.Pending;
const reviews = @import("domain/importing/review.zig");
const model = @import("domain/ledger/transaction.zig");
const links = @import("domain/projects/link.zig");
pub const Link = links.Link;
const ids = @import("domain/shared/id.zig");
const Id = ids.Id;
const Money = @import("domain/shared/money.zig").Money;
const refusals = @import("domain/shared/refusal.zig");
const Refusal = refusals.Refusal;

/// It moves in the account the value of the line.
pub fn write(into: *Pending, line: reviews.Line, entry: pending.Entry) Allocator.Error!?Refusal {
    const category = entry.category orelse return .validation("import.category.required");

    const texts = @import("commons/text.zig");
    const description = texts.strip(entry.description);

    const creation = @import("domain/ledger/create.zig");
    const spec: creation.CreateSpec = .{
        .id = into.source.next(),
        .name = line.parsed.name,
        .description = if (description.len == 0) line.parsed.name else description,
        .date = line.parsed.date,
        .legs = try legsOf(into, line.parsed.amount, category),
        .source = into.source,
    };
    const written = switch (try creation.create(into.ledger, into.a, spec)) {
        .refused => |refused| return refused,
        .done => |done| done,
    };
    try count(into, line.parsed.name, category);
    return keep(into, written, category, entry.link);
}

fn legsOf(into: *Pending, amount: Money, category: Id) Allocator.Error![]const model.Leg {
    const size = amount.magnitude();
    const to = if (amount.isPositive()) into.account else category;
    const from = if (amount.isPositive()) category else into.account;
    return into.a.dupe(model.Leg, &.{
        .{ .id = into.source.next(), .account = from, .direction = .outgoing, .amount = size },
        .{ .id = into.source.next(), .account = to, .direction = .incoming, .amount = size },
    });
}

/// The rule of the name is used when the line goes where it says.
fn count(into: *Pending, name: []const u8, category: Id) Allocator.Error!void {
    const found = try into.ledger.rules.of(into.a, name) orelse return;
    if (!ids.eql(found.category, category)) return;
    const slot = try into.changes.rules.getOrPutValue(into.a, found.id, found);
    slot.value_ptr.uses += 1;
}

fn keep(into: *Pending, written: model.Transaction, category: Id, link: ?Link) Allocator.Error!?Refusal {
    var transaction = written;
    if (link) |wanted| {
        const rows: []const links.Row = &.{.{ .account = category, .link = wanted }};
        switch (try links.link(into.ledger, into.a, written, rows)) {
            .refused => |refused| return refused,
            .done => |linked| {
                transaction = linked.transaction;
                try into.changes.items.appendSlice(into.a, linked.items);
            },
        }
    }
    try into.changes.transactions.put(into.a, transaction.id, transaction);
    return null;
}
