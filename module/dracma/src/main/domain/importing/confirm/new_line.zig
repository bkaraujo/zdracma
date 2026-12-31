//! A line written as a transaction of two legs, between the account and the category.
const std = @import("std");
const Allocator = std.mem.Allocator;

const pending = @import("domain/importing/confirm/pending.zig");
const Pending = pending.Pending;
const reviews = @import("domain/importing/review.zig");
const rules = @import("domain/importing/rule.zig");
const model = @import("domain/ledger.zig").transaction;
const links = @import("domain/projects.zig").link;
pub const Link = links.Link;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;
const refusals = @import("domain/shared.zig").refusal;
const Refusal = refusals.Refusal;

/// It moves in the account the value of the line.
pub fn write(into: *Pending, line: reviews.Line, entry: pending.Entry) Allocator.Error!?Refusal {
    const category = entry.category orelse return .validation("import.category.required");

    const texts = @import("commons/text.zig");
    const description = texts.strip(entry.description);

    const creation = @import("domain/ledger.zig").transaction.creation;
    const spec: creation.CreateSpec = .{
        .id = into.source.next(),
        .name = line.parsed.name,
        .description = if (description.len == 0) line.parsed.name else description,
        .note = line.note(),
        .date = line.parsed.date,
        .legs = try legsOf(into, line.parsed.amount, category),
        .source = into.source,
    };
    const written = switch (try creation.create(into.ledger, into.a, spec)) {
        .refused => |refused| return refused,
        .done => |done| done,
    };
    if (line.rule) |rule| try count(into, rule);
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

/// The rule of the name is used by the line, whatever was changed in it by hand.
fn count(into: *Pending, rule: rules.Rule) Allocator.Error!void {
    const slot = try into.changes.rules.getOrPutValue(into.a, rule.id, rule);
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
