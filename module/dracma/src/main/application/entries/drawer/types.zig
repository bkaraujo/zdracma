//! The types of `entries/drawer`.
const entries = @import("application/entries/use_case.zig");
const date = @import("commons/time.zig").date;
const lines = @import("domain/ledger.zig").transaction.lines;
const model = @import("domain/ledger.zig").transaction;
const Transaction = model.Transaction;
const updates = @import("domain/ledger.zig").transaction.update;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// A line with the day it counts, the names of what it moves, and what can be done to it.
pub const Row = struct {
    line: lines.Line,
    day: date.Date,
    from: []const u8,
    to: []const u8,
    item: []const u8,
    /// Of a closed month: it stays as it is.
    locked: bool,
    /// Its installment has no reversal yet.
    reversible: bool,
};

/// A year the lines of the purchase fall in: how many, and what they move.
pub const Year = struct { year: u16, count: usize = 0, cents: i64 = 0 };

/// What the drawer of the transaction `found` shows.
pub const Drawer = struct {
    found: *const Transaction,
    rows: []const Row,
    /// The reversals and refunds.
    undoings: []const Row,
    years: []const Year,
    /// The accounts in use and the items of the open projects, to pick from.
    accounts: []const entries.Choice,
    items: []const entries.Choice,
};

/// A line as it comes back: `source` is the line it was (none for a new one).
pub const EditedLine = struct {
    source: ?u32 = null,
    from: ?Id = null,
    to: ?Id = null,
    day: date.Date,
    /// 0 for what is paid at once.
    installment: u16 = 0,
    memo: []const u8 = "",
    item: ?Id = null,
    cents: i64 = 0,
};

/// What Salvar sends back: the whole entry as it is to be, with all its lines.
pub const Edit = struct {
    id: Id,
    title: []const u8,
    note: []const u8 = "",
    realized: bool = true,
    lines: []const EditedLine,
    source: ids.Source,
};

/// A line of the drawer as it shows: the names of what it moves, not their ids.
pub const Seen = struct {
    /// Zero for what is paid at once.
    installment: u16 = 0,
    day: date.Date,
    from: []const u8,
    to: []const u8,
    memo: ?[]const u8 = null,
    item: []const u8,
    value: Money,
    locked: bool = false,
    reversible: bool = false,
    refund: bool = false,
};

/// What the drawer of an entry shows, apart from the lists it picks from.
pub const Sheet = struct {
    title: []const u8,
    note: ?[]const u8 = null,
    day: date.Date,
    value: Money,
    realized: bool,
    installments: u16,
    lines: []const Seen,
    undoings: []const Seen,
    years: []const Year,
};

pub const Saved = @import("domain/shared.zig").refusal.Outcome(lines.Line);

pub const Outcome = @import("domain/shared.zig").refusal.Outcome(updates.UpdateSpec);
