//! The messages of Importação and Conflitos, in Protocol Buffers (`commons/protobuf.zig`): the file sent and what was
//! chosen of it, the review the server computes, and the transactions held in the queue of conflicts. Ids travel as
//! their 16 bytes, money as cents, a day as days since 1970-01-01. Every default is the zero of its type, as the wire
//! leaves it out.
const std = @import("std");
const Allocator = std.mem.Allocator;

const reviews = @import("application/usecases/review_use_case.zig");
const date = @import("domain/shared.zig").date;

/// An id on the wire: its 16 bytes.
const Id = [16]u8;

/// What was chosen of a line: imported or not, into which category (none keeps the one suggested) and with what
/// description (blank keeps the one suggested).
pub const ImportChoice = struct {
    index: u32 = 0,
    include: bool = false,
    category: ?Id = null,
    description: []const u8 = "",
    pub const protobuf = .{ .index = 1, .include = 2, .category = 3, .description = .{ 4, .string } };
};

/// The file of a bank, the password of the PDF when it asks, the account (none for the most likely) and the choices;
/// `accept_difference` writes even when the lines don't add up to the total declared.
pub const ImportFile = struct {
    bytes: []const u8 = "",
    password: []const u8 = "",
    account: ?Id = null,
    choices: []const ImportChoice = &.{},
    accept_difference: bool = false,
    pub const protobuf = .{ .bytes = 1, .password = .{ 2, .string }, .account = 3, .choices = 4, .accept_difference = 5 };
};

/// The bank of a document. The numbers of these four enums are those of the use case's: `reviewOf` converts by number.
pub const Issuer = enum(u32) { btg = 0, sicoob = 1, santander = 2, flash = 3 };
/// The statement of an account, or the invoice of a card.
pub const DocumentKind = enum(u32) { statement = 0, invoice = 1 };
/// Whether a line is in the ledger already, or of a month closed there: only a new one is imported.
pub const LineStatus = enum(u32) { new = 0, duplicate = 1, closed = 2 };
/// Why a line goes where it goes: a rule, the history of its name, what the client chose, or nothing yet.
pub const Source = enum(u32) { none = 0, rule = 1, history = 2, chosen = 3 };

/// A line of the document: `name` as the bank wrote it, `description` what it is written with (blank repeats the name),
/// and its category, if it has one, with the path and the color the screen shows. A choice names it by `index`.
pub const ImportLine = struct {
    index: u32 = 0,
    day: i32 = 0,
    name: []const u8 = "",
    amount: i64 = 0,
    status: LineStatus = .new,
    include: bool = false,
    category: ?Id = null,
    category_name: []const u8 = "",
    color: u32 = 0,
    source: Source = .none,
    description: []const u8 = "",
    /// Of the prefix the name starts with: the note the line is written with, and the prefix itself; blank without one.
    note: []const u8 = "",
    prefix: []const u8 = "",
    pub const protobuf = .{
        .index = 1, .day = .{ 2, .sint }, .name = .{ 3, .string }, .amount = .{ 4, .sint }, .status = 5, .include = 6, .category = 7,
        .category_name = .{ 8, .string }, .color = 9, .source = 10, .description = .{ 11, .string },
        .note = .{ 12, .string }, .prefix = .{ 13, .string },
    };
};

/// A prefix as it is saved: the category, the description and the note are optional, one of them at least.
pub const ImportPrefixSpec = struct {
    prefix: []const u8 = "",
    description: []const u8 = "",
    category: ?Id = null,
    note: []const u8 = "",
    pub const protobuf = .{ .prefix = .{ 1, .string }, .description = .{ 2, .string }, .category = 3, .note = .{ 4, .string } };
};

/// A prefix of the list: what it gives to the lines whose name starts with it (blank what it does not fill), the category
/// under its groups, and how many lines it was applied to.
pub const ImportPrefix = struct {
    id: Id = @splat(0),
    prefix: []const u8 = "",
    description: []const u8 = "",
    category: ?Id = null,
    category_name: []const u8 = "",
    note: []const u8 = "",
    uses: u32 = 0,
    pub const protobuf = .{
        .id = 1, .prefix = .{ 2, .string }, .description = .{ 3, .string }, .category = 4, .category_name = .{ 5, .string },
        .note = .{ 6, .string }, .uses = 7,
    };
};

/// Prefixos: those with what was searched, in alphabetical order.
pub const ImportPrefixes = struct {
    prefixes: []const ImportPrefix = &.{},
    pub const protobuf = .{ .prefixes = 1 };
};

/// An account the document may go into.
pub const ImportAccount = struct {
    id: Id = @splat(0),
    name: []const u8 = "",
    pub const protobuf = .{ .id = 1, .name = .{ 2, .string } };
};

/// The document read and its lines against the account; what the choices come to, and why Importar can't go yet.
pub const ImportReview = struct {
    issuer: Issuer = .btg,
    kind: DocumentKind = .statement,
    /// The last four digits of the number, when the document shows them.
    digits: []const u8 = "",
    from: i32 = 0,
    to: i32 = 0,
    declared: i64 = 0,
    total: i64 = 0,
    matches: bool = false,
    accounts: []const ImportAccount = &.{},
    account: Id = @splat(0),
    lines: []const ImportLine = &.{},
    count: u32 = 0,
    chosen_total: i64 = 0,
    missing: u32 = 0,
    duplicates: u32 = 0,
    warning: []const u8 = "",
    pub const protobuf = .{
        .issuer = 1, .kind = 2, .digits = .{ 3, .string }, .from = .{ 4, .sint }, .to = .{ 5, .sint }, .declared = .{ 6, .sint },
        .total = .{ 7, .sint }, .matches = 8, .accounts = 9, .account = 10, .lines = 11, .count = 12, .chosen_total = .{ 13, .sint },
        .missing = 14, .duplicates = 15, .warning = .{ 16, .string },
    };
};

/// Why a transaction is held: an account of it was deleted, or its month is closed.
pub const Reason = enum(u32) { month_closed = 0, account_deleted = 1 };

/// A transaction in the queue of conflicts, as Conflitos shows it.
pub const Held = struct {
    id: Id = @splat(0),
    day: i32 = 0,
    description: []const u8 = "",
    reason: Reason = .month_closed,
    amount: i64 = 0,
    pub const protobuf = .{ .id = 1, .day = .{ 2, .sint }, .description = .{ 3, .string }, .reason = 4, .amount = .{ 5, .sint } };
};

/// The queue of conflicts.
pub const Conflicts = struct {
    held: []const Held = &.{},
    pub const protobuf = .{ .held = 1 };
};

// To the wire.

pub fn reviewOf(scratch: Allocator, found: reviews.Review) Allocator.Error!ImportReview {
    const accounts = try scratch.alloc(ImportAccount, found.accounts.len);
    for (accounts, found.accounts) |*slot, account| slot.* = .{ .id = account.id, .name = account.name };
    const lines = try scratch.alloc(ImportLine, found.lines.len);
    for (lines, found.lines) |*slot, line| slot.* = .{
        .index = line.index,
        .day = date.serial(line.day),
        .name = line.name,
        .amount = line.amount.cents,
        .status = @enumFromInt(@intFromEnum(line.status)),
        .include = line.include,
        .category = line.category,
        .category_name = line.category_name,
        .color = line.color,
        .source = @enumFromInt(@intFromEnum(line.source)),
        .description = line.description,
        .note = line.note,
        .prefix = line.prefix,
    };
    const document = found.document;
    return .{
        .issuer = @enumFromInt(@intFromEnum(document.issuer)),
        .kind = @enumFromInt(@intFromEnum(document.kind)),
        .digits = if (document.account) |digits| try scratch.dupe(u8, &digits) else "",
        .from = date.serial(document.from),
        .to = date.serial(document.to),
        .declared = document.declared.cents,
        .total = found.total.cents,
        .matches = found.matches,
        .accounts = accounts,
        .account = found.account,
        .lines = lines,
        .count = found.count,
        .chosen_total = found.chosen_total.cents,
        .missing = found.missing,
        .duplicates = found.duplicates,
        .warning = found.warning,
    };
}

pub fn prefixesOf(scratch: Allocator, found: []const @import("application/usecases/importing_use_case.zig").Prefix) Allocator.Error!ImportPrefixes {
    const prefixes = try scratch.alloc(ImportPrefix, found.len);
    for (prefixes, found) |*slot, each| slot.* = .{
        .id = each.id,
        .prefix = each.prefix,
        .description = each.description orelse "",
        .category = each.category,
        .category_name = each.category_name,
        .note = each.note orelse "",
        .uses = each.uses,
    };
    return .{ .prefixes = prefixes };
}

pub fn conflictsOf(scratch: Allocator, found: []const reviews.Held) Allocator.Error!Conflicts {
    const held = try scratch.alloc(Held, found.len);
    for (held, found) |*slot, each| slot.* = .{
        .id = each.id,
        .day = date.serial(each.day),
        .description = each.description,
        .reason = if (each.account_deleted) .account_deleted else .month_closed,
        .amount = each.amount.cents,
    };
    return .{ .held = held };
}

// From the wire.

pub fn prefixFrom(id: Id, sent: ImportPrefixSpec) @import("domain/importing/rule.zig").Spec {
    return .{ .id = id, .prefix = sent.prefix, .category = sent.category, .description = sent.description, .note = sent.note };
}

pub fn choicesFrom(scratch: Allocator, file: ImportFile) Allocator.Error![]const reviews.Choice {
    const result = try scratch.alloc(reviews.Choice, file.choices.len);
    for (result, file.choices) |*slot, choice| {
        slot.* = .{ .index = choice.index, .include = choice.include, .category = choice.category, .description = choice.description };
    }
    return result;
}
