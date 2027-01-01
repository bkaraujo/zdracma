//! The types of `wire/ledger_wire`.
const std = @import("std");
const Allocator = std.mem.Allocator;

const Id = @import("domain/shared.zig").id.Id;
const View = @import("infrastructure/http/wire/view_wire.zig").View;

/// What stops a message on the way in: a value out of range, or no memory.
pub const Error = error{Invalid} || Allocator.Error;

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

/// The version after a change was kept, and what the screens the client named show with it (`http/server/kept_views.zig`).
pub const Kept = struct {
    version: u64 = 0,
    views: []const View = &.{},
    pub const protobuf = .{ .version = 1, .views = 2 };
};
