//! The messages of the API of a ledger between the client and the server, in Protocol Buffers (`commons/protobuf.zig`):
//! one message for each thing of the ledger, and the payloads of the events that change it, with the numbers of the
//! oneof of a payload those of the tags of `domain/replication/event.zig`. The server and the client both import it; neither imports the
//! other. Ids travel as their 16 bytes, money as cents, a date as days since 1970-01-01. What comes from the wire is
//! checked on the way in: a number out of range or a day that is no day is `error.Invalid`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const budgets = @import("domain/budget/budget.zig");
const charts = @import("domain/ledger/chart.zig");
const model = @import("domain/ledger/transaction.zig");
const projects = @import("domain/projects/store.zig");
const events = @import("domain/replication/event.zig");
const date = @import("domain/shared/date.zig");
const Id = @import("domain/shared/id.zig").Id;
const Money = @import("domain/shared/money.zig").Money;

/// What stops a message on the way in: a value out of range, or no memory.
pub const Error = error{Invalid} || Allocator.Error;

/// The days of 0001-01-01 and of 9999-12-31: a day out of them is none.
pub const first_day = -719162;
pub const last_day = 2932896;

/// The type of an account; this enum and the next two are matched to the domain's by name (`mapped`), not by number.
pub const Type = enum(u32) { bank = 0, cash = 1, credit = 2, broker = 3, asset = 4, liability = 5, equity = 6, expense = 7, income = 8 };
/// Whether a leg comes into its account or goes out of it.
pub const Direction = enum(u32) { incoming = 0, outgoing = 1 };
/// What a leg is: of the purchase, of the reversal of an installment, or of a refund.
pub const LegKind = enum(u32) { purchase = 0, reversal = 1, refund = 2 };

/// An account of the chart: no `parent` for a root, the days of closing and of payment only for a card. The server
/// gives the `sequence` (the order of first write): the one a client sends is not taken.
pub const Account = struct {
    id: Id = @splat(0),
    sequence: u32 = 0,
    parent: ?Id = null,
    name: []const u8 = "",
    type: Type = .bank,
    inactive: bool = false,
    closing_day: ?u32 = null,
    due_day: ?u32 = null,
    pub const protobuf = .{
        .id = 1, .sequence = 2, .parent = 3, .name = .{ 4, .string }, .type = 5, .inactive = 6, .closing_day = 7, .due_day = 8,
    };
};

/// An account made inactive, or active again.
pub const Inactivation = struct {
    id: Id = @splat(0),
    inactive: bool = false,
    pub const protobuf = .{ .id = 1, .inactive = 2 };
};

/// An account removed, and where its legs go.
pub const Deletion = struct {
    account: Id = @splat(0),
    rebase: ?Id = null,
    pub const protobuf = .{ .account = 1, .rebase = 2 };
};

/// A leg of a transaction: no `installment` for what is paid at once, `item` for one on the item of a project. Without
/// `realized` it takes the mark of the leg it replaces, or of the transaction.
pub const Leg = struct {
    id: Id = @splat(0),
    account: Id = @splat(0),
    direction: Direction = .incoming,
    /// Cents, positive.
    amount: i64 = 0,
    installment: ?u32 = null,
    due: ?i32 = null,
    realized: ?bool = null,
    kind: LegKind = .purchase,
    memo: ?[]const u8 = null,
    item: ?Id = null,
    pub const protobuf = .{
        .id = 1,                 .account = 2,   .direction = 3, .amount = .{ 4, .sint }, .installment = 5, .due = .{ 6, .sint },
        .realized = 7,           .kind = 8,      .memo = .{ 9, .string },                  .item = 10,
    };
};

/// A transaction whole, with its legs; `written` keeps the order of first write.
pub const Transaction = struct {
    id: Id = @splat(0),
    written: u64 = 0,
    name: ?[]const u8 = null,
    description: ?[]const u8 = null,
    note: ?[]const u8 = null,
    date: i32 = 0,
    installments: u32 = 1,
    realized: bool = true,
    legs: []const Leg = &.{},
    pub const protobuf = .{
        .id = 1, .written = 2, .name = .{ 3, .string }, .description = .{ 4, .string }, .note = .{ 5, .string },
        .date = .{ 6, .sint }, .installments = 7, .realized = 8, .legs = 9,
    };
};

/// A month of a year, 1 to 12.
pub const Month = struct {
    year: u32 = 0,
    month: u32 = 0,
    pub const protobuf = .{ .year = 1, .month = 2 };
};

/// The latest stamp known of a device.
pub const Seen = struct {
    device: Id = @splat(0),
    hlc: u64 = 0,
    pub const protobuf = .{ .device = 1, .hlc = 2 };
};

/// The month closed (none when it is reopened), and what the device knew when closing it.
pub const Closing = struct {
    period: ?Month = null,
    seen: []const Seen = &.{},
    pub const protobuf = .{ .period = 1, .seen = 2 };
};

/// What an account of income or expense is expected to move in a month (1 to 12), in cents.
pub const BudgetItem = struct {
    account: Id = @splat(0),
    month: u32 = 0,
    amount: i64 = 0,
    pub const protobuf = .{ .account = 1, .month = 2, .amount = .{ 3, .sint } };
};

/// The budget of a year, whole: there is one by year.
pub const Budget = struct {
    year: u32 = 0,
    items: []const BudgetItem = &.{},
    pub const protobuf = .{ .year = 1, .items = 2 };
};

/// A project, in one group at most.
pub const Project = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    group: ?Id = null,
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string }, .group = 3 };
};

/// A group of projects.
pub const Group = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string } };
};

/// An item of a project: the account of its category and what it expects, in cents. `written` keeps the order of first
/// write.
pub const Item = struct {
    id: Id = @splat(0),
    project: Id = @splat(0),
    account: Id = @splat(0),
    description: []const u8 = "",
    expected: i64 = 0,
    written: u64 = 0,
    pub const protobuf = .{ .id = 1, .project = 2, .account = 3, .description = .{ 4, .string }, .expected = .{ 5, .sint }, .written = 6 };
};

/// The day a project was archived; none when it is reopened.
pub const Archiving = struct {
    project: Id = @splat(0),
    on: ?i32 = null,
    pub const protobuf = .{ .project = 1, .on = .{ 2, .sint } };
};

/// A rule of the import: a line whose name starts with `prefix` takes the category, the description and the note it has;
/// `uses` counts the lines imported with it.
pub const Rule = struct {
    id: Id = @splat(0),
    prefix: []const u8 = "",
    category: ?Id = null,
    uses: u32 = 0,
    description: ?[]const u8 = null,
    note: ?[]const u8 = null,
    pub const protobuf = .{ .id = 1, .prefix = .{ 2, .string }, .category = 3, .uses = 4, .description = .{ 5, .string }, .note = .{ 6, .string } };
};

/// The five roots of a new ledger.
pub const Created = struct {
    roots: []const Id = &.{},
    pub const protobuf = .{ .roots = 1 };
};

/// What was deleted: a transaction, a project, a group, an item or a rule; or the transaction taken out of the queue
/// of conflicts.
pub const Removed = struct {
    id: Id = @splat(0),
    pub const protobuf = .{ .id = 1 };
};

/// The payload of an event; each member has the number of its tag on disk.
pub const Payload = struct {
    change: ?union(enum) {
        ledger_created: Created,
        account_created: Account,
        account_changed: Account,
        account_frozen: Inactivation,
        account_deleted: Deletion,
        transaction_written: Transaction,
        transaction_deleted: Removed,
        ledger_closed: Closing,
        budget_saved: Budget,
        project_saved: Project,
        project_deleted: Removed,
        group_saved: Group,
        group_deleted: Removed,
        item_saved: Item,
        item_deleted: Removed,
        rule_saved: Rule,
        rule_deleted: Removed,
        project_archived: Archiving,
        conflict_discarded: Removed,
        transaction_held: Transaction,
    } = null,
    pub const protobuf = .{ .change = .{
        .ledger_created = 1,      .account_created = 2,  .account_changed = 3,    .account_frozen = 4,
        .account_deleted = 5,     .transaction_written = 6, .transaction_deleted = 7, .ledger_closed = 8,
        .budget_saved = 9,        .project_saved = 10,   .project_deleted = 11,   .group_saved = 12,
        .group_deleted = 13,      .item_saved = 14,      .item_deleted = 15,      .rule_saved = 17,
        .rule_deleted = 18,       .project_archived = 19, .conflict_discarded = 20, .transaction_held = 30,
    } };
};

/// The ledger as it is kept, as the payloads that rebuild it, and its version.
pub const State = struct {
    version: u64 = 0,
    payloads: []const Payload = &.{},
    pub const protobuf = .{ .version = 1, .payloads = 2 };
};

/// What one change did, made on the version the client read: the server stamps and applies it.
pub const Change = struct {
    version: u64 = 0,
    payloads: []const Payload = &.{},
    pub const protobuf = .{ .version = 1, .payloads = 2 };
};

pub const View = @import("infrastructure/http/wire/view_wire.zig").View;

/// The version after a change was kept, and what the screens the client named show with it (`http/server/kept_views.zig`).
pub const Kept = struct {
    version: u64 = 0,
    views: []const View = &.{},
    pub const protobuf = .{ .version = 1, .views = 2 };
};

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

    const chart_edit = @import("domain/ledger/chart_edit.zig");
    const removal = @import("domain/ledger/removal.zig");

    const rules = @import("domain/importing/rule.zig");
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
    const kinds = @import("domain/ledger/kind.zig");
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
    if (days < first_day or days > last_day) return error.Invalid;
    return date.fromSerial(days);
}

fn optionalDay(days: ?i32) error{Invalid}!?date.Date {
    return if (days) |given| try day(given) else null;
}
