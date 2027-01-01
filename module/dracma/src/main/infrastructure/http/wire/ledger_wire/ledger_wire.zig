//! The functions of `wire/ledger_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const date = @import("commons/time.zig").date;
const budgets = @import("domain/ledger.zig").budgets;
const charts = @import("domain/ledger.zig").chart;
const model = @import("domain/ledger.zig").transaction;
const projects = @import("domain/ledger.zig").projects;
const events = @import("domain/replication.zig").event;
const Id = @import("domain/shared.zig").id.Id;
const Money = @import("domain/shared.zig").money.Money;
const types = @import("infrastructure/http/wire/ledger_wire/types.zig");
const Account = types.Account;
const Budget = types.Budget;
const BudgetItem = types.BudgetItem;
const Closing = types.Closing;
const Direction = types.Direction;
const Error = types.Error;
const Item = types.Item;
const Leg = types.Leg;
const LegKind = types.LegKind;
const Month = types.Month;
const Payload = types.Payload;
const Rule = types.Rule;
const Seen = types.Seen;
const Transaction = types.Transaction;
const Type = types.Type;

// To the wire.

/// One prong for each kind of event.
// complexity: 22
pub fn payloadOf(scratch: Allocator, payload: events.Payload) Allocator.Error!Payload {
    return .{ .change = switch (payload) {
        .ledger_created => |spec| .{ .ledger_created = .{ .roots = try scratch.dupe(Id, &spec.roots) } },
        .account_created => |account| .{ .account_created = accountOf(account) },
        .account_changed => |account| .{ .account_changed = accountOf(account) },
        .account_frozen => |spec| .{ .account_frozen = .{ .id = spec.id, .inactive = spec.inactive } },
        .account_deleted => |spec| .{ .account_deleted = .{ .account = spec.account, .rebase = spec.rebase } },
        .transaction_written => |transaction| .{ .transaction_written = try transactionOf(scratch, transaction) },
        .transaction_held => |transaction| .{ .transaction_held = try transactionOf(scratch, transaction) },
        .transaction_deleted => |spec| .{ .transaction_deleted = .{ .id = spec.id } },
        .conflict_discarded => |spec| .{ .conflict_discarded = .{ .id = spec.id } },
        .ledger_closed => |spec| .{ .ledger_closed = try closingOf(scratch, spec) },
        .budget_saved => |budget| .{ .budget_saved = try budgetOf(scratch, budget) },
        .project_saved => |project| .{ .project_saved = .{ .id = project.id, .name = project.name, .group = project.group } },
        .project_deleted => |spec| .{ .project_deleted = .{ .id = spec.id } },
        .group_saved => |group| .{ .group_saved = .{ .id = group.id, .name = group.name } },
        .group_deleted => |spec| .{ .group_deleted = .{ .id = spec.id } },
        .item_saved => |item| .{ .item_saved = itemOf(item) },
        .item_deleted => |spec| .{ .item_deleted = .{ .id = spec.id } },
        .rule_saved => |rule| .{ .rule_saved = same(Rule, rule) },
        .rule_deleted => |spec| .{ .rule_deleted = .{ .id = spec.id } },
        .project_archived => |spec| .{ .project_archived = .{ .project = spec.project, .on = if (spec.on) |on| date.serial(on) else null } },
    } };
}

fn accountOf(account: charts.Account) Account {
    return .{
        .id = account.id,
        .sequence = account.sequence,
        .parent = account.parent,
        .name = account.name,
        .type = mapped(Type, account.type),
        .inactive = account.inactive,
        .closing_day = wide(account.closing_day),
        .due_day = wide(account.due_day),
    };
}

fn wide(value: anytype) ?u32 {
    return if (value) |given| given else null;
}

fn transactionOf(scratch: Allocator, transaction: model.Transaction) Allocator.Error!Transaction {
    const legs = try scratch.alloc(Leg, transaction.legs.len);
    for (legs, transaction.legs) |*slot, leg| slot.* = .{
        .id = leg.id,
        .account = leg.account,
        .direction = mapped(Direction, leg.direction),
        .amount = leg.amount.cents,
        .installment = wide(leg.installment),
        .due = if (leg.due) |due| date.serial(due) else null,
        .realized = leg.realized,
        .kind = mapped(LegKind, leg.kind),
        .memo = leg.memo,
        .item = leg.item,
    };
    return .{
        .id = transaction.id,
        .written = transaction.written,
        .name = transaction.name,
        .description = transaction.description,
        .note = transaction.note,
        .date = date.serial(transaction.date),
        .installments = transaction.installments,
        .realized = transaction.realized,
        .legs = legs,
    };
}

fn closingOf(scratch: Allocator, closing: events.Closing) Allocator.Error!Closing {
    const seen = try scratch.alloc(Seen, closing.seen.len);
    for (seen, closing.seen) |*slot, entry| slot.* = .{ .device = entry.device, .hlc = entry.hlc };
    const period: ?Month = if (closing.period) |month| .{ .year = month.year, .month = month.month } else null;
    return .{ .period = period, .seen = seen };
}

fn budgetOf(scratch: Allocator, budget: budgets.Budget) Allocator.Error!Budget {
    const items = try scratch.alloc(BudgetItem, budget.items.len);
    for (items, budget.items) |*slot, item| slot.* = .{ .account = item.account, .month = item.month, .amount = item.amount.cents };
    return .{ .year = budget.year, .items = items };
}

fn itemOf(item: projects.Item) Item {
    return .{
        .id = item.id,
        .project = item.project,
        .account = item.account,
        .description = item.description,
        .expected = item.expected.cents,
        .written = item.written,
    };
}

// From the wire.

/// One prong for each kind of event, and none.
// complexity: 22
pub fn payloadFrom(scratch: Allocator, payload: Payload) Error!events.Payload {
    const change = payload.change orelse return error.Invalid;

    const chart_edit = @import("domain/ledger.zig").chart.edit;
    const removal = @import("domain/ledger.zig").chart.removal;

    const rules = @import("domain/ledger.zig").rules;
    return switch (change) {
        .ledger_created => |spec| .{ .ledger_created = .{ .roots = try rootsFrom(spec.roots) } },
        .account_created => |account| .{ .account_created = try accountFrom(account) },
        .account_changed => |account| .{ .account_changed = try accountFrom(account) },
        .account_frozen => |spec| .{ .account_frozen = chart_edit.Inactivation{ .id = spec.id, .inactive = spec.inactive } },
        .account_deleted => |spec| .{ .account_deleted = removal.Deletion{ .account = spec.account, .rebase = spec.rebase } },
        .transaction_written => |transaction| .{ .transaction_written = try transactionFrom(scratch, transaction) },
        .transaction_held => |transaction| .{ .transaction_held = try transactionFrom(scratch, transaction) },
        .transaction_deleted => |spec| .{ .transaction_deleted = .{ .id = spec.id } },
        .conflict_discarded => |spec| .{ .conflict_discarded = .{ .id = spec.id } },
        .ledger_closed => |spec| .{ .ledger_closed = try closingFrom(scratch, spec) },
        .budget_saved => |budget| .{ .budget_saved = try budgetFrom(scratch, budget) },
        .project_saved => |project| .{ .project_saved = .{ .id = project.id, .name = project.name, .group = project.group } },
        .project_deleted => |spec| .{ .project_deleted = .{ .id = spec.id } },
        .group_saved => |group| .{ .group_saved = .{ .id = group.id, .name = group.name } },
        .group_deleted => |spec| .{ .group_deleted = .{ .id = spec.id } },
        .item_saved => |item| .{ .item_saved = itemFrom(item) },
        .item_deleted => |spec| .{ .item_deleted = .{ .id = spec.id } },
        .rule_saved => |rule| .{ .rule_saved = same(rules.Rule, rule) },
        .rule_deleted => |spec| .{ .rule_deleted = .{ .id = spec.id } },
        .project_archived => |spec| .{ .project_archived = .{ .project = spec.project, .on = try optionalDay(spec.on) } },
    };
}

fn rootsFrom(roots: []const Id) Error![5]Id {
    if (roots.len != 5) return error.Invalid;
    return roots[0..5].*;
}

fn accountFrom(account: Account) Error!charts.Account {
    const kinds = @import("domain/ledger.zig").kind;
    return .{
        .id = account.id,
        .sequence = account.sequence,
        .parent = account.parent,
        .name = account.name,
        .type = mapped(kinds.Type, account.type),
        .inactive = account.inactive,
        .closing_day = try optionalNumber(u8, account.closing_day),
        .due_day = try optionalNumber(u8, account.due_day),
    };
}

fn transactionFrom(scratch: Allocator, transaction: Transaction) Error!model.Transaction {
    const legs = try scratch.alloc(model.Leg, transaction.legs.len);
    for (legs, transaction.legs) |*slot, leg| slot.* = .{
        .id = leg.id,
        .account = leg.account,
        .direction = mapped(model.Direction, leg.direction),
        .amount = Money.of(leg.amount),
        .installment = try optionalNumber(u16, leg.installment),
        .due = try optionalDay(leg.due),
        .realized = leg.realized,
        .kind = mapped(model.LegKind, leg.kind),
        .memo = leg.memo,
        .item = leg.item,
    };
    return .{
        .id = transaction.id,
        .written = transaction.written,
        .name = transaction.name,
        .description = transaction.description,
        .note = transaction.note,
        .date = try day(transaction.date),
        .installments = try number(u16, transaction.installments),
        .realized = transaction.realized,
        .legs = legs,
    };
}

fn closingFrom(scratch: Allocator, closing: Closing) Error!events.Closing {
    const seen = try scratch.alloc(events.Seen, closing.seen.len);
    for (seen, closing.seen) |*slot, entry| slot.* = .{ .device = entry.device, .hlc = entry.hlc };
    const month = closing.period orelse return .{ .period = null, .seen = seen };
    const period: date.YearMonth = .{ .year = try number(u16, month.year), .month = try number(u8, month.month) };
    return if (date.valid(date.first(period))) .{ .period = period, .seen = seen } else error.Invalid;
}

fn budgetFrom(scratch: Allocator, budget: Budget) Error!budgets.Budget {
    const items = try scratch.alloc(budgets.Item, budget.items.len);
    for (items, budget.items) |*slot, item| {
        slot.* = .{ .account = item.account, .month = try number(u8, item.month), .amount = Money.of(item.amount) };
    }
    return .{ .year = try number(u16, budget.year), .items = items };
}

fn itemFrom(item: Item) projects.Item {
    return .{
        .id = item.id,
        .project = item.project,
        .account = item.account,
        .description = item.description,
        .expected = Money.of(item.expected),
        .written = item.written,
    };
}

/// A rule, of the domain or of the wire: both have the same fields.
fn same(comptime To: type, rule: anytype) To {
    return .{
        .id = rule.id,
        .prefix = rule.prefix,
        .category = rule.category,
        .uses = rule.uses,
        .description = rule.description,
        .note = rule.note,
    };
}

/// The enum `To` of the same name as `from`.
fn mapped(comptime To: type, from: anytype) To {
    return switch (from) {
        inline else => |tag| @field(To, @tagName(tag)),
    };
}

fn number(comptime T: type, value: u32) error{Invalid}!T {
    return std.math.cast(T, value) orelse error.Invalid;
}

fn optionalNumber(comptime T: type, value: ?u32) error{Invalid}!?T {
    return if (value) |given| try number(T, given) else null;
}

/// The day of `days` since 1970-01-01, refused out of the years 1 to 9999.
pub fn day(days: i32) error{Invalid}!date.Date {
    return date.ofSerial(days) orelse error.Invalid;
}

fn optionalDay(days: ?i32) error{Invalid}!?date.Date {
    return if (days) |given| try day(given) else null;
}
