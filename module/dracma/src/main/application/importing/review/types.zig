//! The types of `importing/review`. The functions are in the other files of the directory; a type names the ones that
//! are its methods.
const review_use_case = @import("application/importing/review/review_use_case.zig");
const date = @import("commons/time.zig").date;
const documents = @import("domain/importing.zig").document;
const Document = documents.Document;
const reviews = @import("domain/importing.zig").review;
const ledgers = @import("domain/ledger.zig");
const Ledger = ledgers.Ledger;
const Money = @import("domain/shared.zig").money.Money;
const ids = @import("domain/shared.zig").id;
const Id = ids.Id;

/// What the client chose for a line: imported or not, into which category (none keeps the one suggested) and with what
/// description (blank keeps the one suggested).
pub const Choice = struct { index: u32, include: bool, category: ?Id = null, description: []const u8 = "" };

/// Why a line goes where it goes: a rule, the history of its name, the client's choice, or nothing yet.
pub const Source = enum { none, rule, history, chosen };

/// A line of the document as the screen shows it, the client's choice already in it.
pub const Line = struct {
    index: u32,
    day: date.Date,
    /// As the bank wrote it.
    name: []const u8,
    /// What it is written with: the one typed, that of the prefix, or the most used for the name; blank repeats the name.
    description: []const u8,
    amount: Money,
    status: reviews.Status,
    /// Only a new line is imported.
    include: bool,
    category: ?Id,
    /// "Moradia · Aluguel": the category under its groups, without the root.
    category_name: []const u8,
    color: u32,
    source: Source,
    /// The note it is written with, of the prefix; blank without one.
    note: []const u8,
    /// The prefix its name starts with; blank without one.
    prefix: []const u8,
};

/// An account the document may go into.
pub const Account = struct { id: Id, name: []const u8 };

/// The document against an account, and what the choices come to.
pub const Review = struct {
    document: Document,
    /// Those the document may go into, in the order of the chart.
    accounts: []const Account,
    account: Id,
    /// What the lines add up to, against what the document declares.
    total: Money,
    matches: bool,
    lines: []const Line,
    /// Of the lines chosen: how many, their total, how many are without a category.
    count: u32,
    chosen_total: Money,
    missing: u32,
    /// Those in the ledger already, without the ones of a month closed.
    duplicates: u32,
    /// Why Importar can't go yet; empty when it can.
    warning: []const u8,
};

/// A transaction held in the queue of conflicts: why, an account of it deleted or its month closed.
pub const Held = struct { id: Id, day: date.Date, description: []const u8, account_deleted: bool, amount: Money };

/// Reads `ledger` and changes nothing: importing is up to `ChangeUseCase`, with what `specOf` makes.
pub const ReviewUseCase = struct {
    ledger: *const Ledger,

    pub const review = review_use_case.review;
    pub const held = review_use_case.held;
};
