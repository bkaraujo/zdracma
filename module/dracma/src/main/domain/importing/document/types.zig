//! The types of `importing/document`.
const date = @import("commons/time.zig").date;
const reading_of = @import("domain/importing/document/reading.zig");
const money = @import("domain/shared.zig").money;

/// Whose files are read. The name of the tag is also what `review.likely` looks for in the names of the accounts.
pub const Issuer = enum { btg, sicoob, santander, flash };

/// The statement of an account, or the invoice of a card, which only goes into a card.
pub const Kind = enum { statement, invoice };

/// Negative is what leaves.
pub const ParsedLine = struct { date: date.Date, name: []const u8, amount: money.Money };

/// A file already read: who issued it, the days it covers (`from` to `to`) and its lines.
pub const Document = struct {
    issuer: Issuer,
    kind: Kind = .statement,
    /// The last four digits of the number.
    account: ?[4]u8 = null,
    from: date.Date,
    to: date.Date,
    /// The total the document declares, which the lines must add up to. A file that shows none is not read.
    declared: money.Money,
    /// Of an invoice of a card: the day it closed and the day it is to be paid.
    closing: ?date.Date = null,
    due: ?date.Date = null,
    lines: []const ParsedLine,

    pub const total = reading_of.total;
};
